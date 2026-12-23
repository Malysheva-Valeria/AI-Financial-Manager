import structlog
from datetime import date, timedelta
from decimal import Decimal
from typing import Optional

from app.application.use_cases.budget.follow_income import follow_income
from app.application.use_cases.plan.build_plan import build_plan
from app.application.use_cases.plan.flexible_spending import flexible_spending
from app.application.use_cases.plan.cash import (
    WALLET_LOOKBACK_DAYS,
)
from app.application.use_cases.plan.irregular_income import (
    IRREGULAR, MONTHLY, carried_over, income_rhythm, received, stretch_allowance,
)
from app.application.use_cases.plan.alerts import goal_alert, large_expense_alert, spending_alert
from app.application.use_cases.plan.forecast import (
    analyze_history,
    detect_recurring,
    forecast_goals,
    history_window,
)
from app.domain.interfaces.unit_of_work import IUnitOfWork
from app.domain.interfaces.repositories import (
    IBudgetRepository,
    IPlanRepository,
    ITransactionRepository,
)
from app.shared.helpers import clip, today as local_today
from app.domain.entities import Goal, Obligation, Transaction
from app.domain.value_objects.money import MAX_AMOUNT, MAX_GOAL_AMOUNT, Money
from app.domain.value_objects.budget_category import BudgetCategory
from app.domain.value_objects.transaction_source import TransactionSource
from app.domain.value_objects.transaction_type import TransactionType

logger = structlog.get_logger()



class NoActiveBudget(Exception):
    """The user has no budget covering today, so there is no income to plan with."""


def _in_currency(transactions: list, currency: str) -> list:
    """The plan is kept in the budget's currency; amounts in another currency cannot be added to it
    (no conversion yet), so they are left out instead of being counted as hryvnias."""
    return [t for t in transactions if t.currency == currency]


def _swap(transactions: list, previous: Transaction, start: date, end: date) -> list:
    """Transactions as they were before an edit."""
    others = [t for t in transactions if t.id != previous.id]
    return others + [previous] if start <= previous.transaction_date <= end else others


def _money(raw, maximum: Decimal = MAX_AMOUNT) -> Decimal:
    return Money.positive(raw, maximum=maximum).amount


class PlanService:
    """Personal plan: obligations, goals and the daily allowance.
    Numbers always come from build_plan(), never from the model."""

    def __init__(
        self,
        plan_repo: IPlanRepository,
        budget_repo: IBudgetRepository,
        transaction_repo: ITransactionRepository,
        ai_service,
        notifier=None,
        language: str = "uk",
        language_for=None,
        *,
        uow: IUnitOfWork,
        income_mode_for=None,
    ):
        self.uow = uow
        self._income_mode_for = income_mode_for   # user_id -> "MONTHLY" | "IRREGULAR"
        self.notifier = notifier
        self.default_language = language if language in ("uk", "en") else "uk"
        self._language_for = language_for
        self.plan_repo = plan_repo
        self.budget_repo = budget_repo
        self.transaction_repo = transaction_repo
        self.ai = ai_service

    # ------------------------------------------------------------------ plan

    def get_plan(self, user_id: int, today: Optional[date] = None, exclude_tx_id: Optional[int] = None,
                 previous: Optional[Transaction] = None) -> dict:
        """Current plan; can exclude one transaction or substitute a pre-edit version."""
        today = today or local_today()
        budget = self.budget_repo.get_current(user_id)
        if not budget:
            raise NoActiveBudget()

        obligations = self.plan_repo.list_obligations(user_id)
        goals = self.plan_repo.list_goals(user_id)
        spent, top, cash = self._flexible_spending(user_id, budget, obligations, today, exclude_tx_id, previous)
        irregular = self._income_mode(user_id) == IRREGULAR
        income, got, carry, rhythm = budget.monthly_income, None, None, None
        if irregular:
            got, carry, rhythm = self._actual_income(user_id, budget, today)
            income = got + carry

        plan = build_plan(
            income=income,
            currency=budget.currency,
            obligations=[(o.id, o.name, o.amount) for o in obligations],
            goals=[
                {"id": g.id, "name": g.name, "target": g.target_amount,
                 "saved": g.saved_amount, "deadline": g.deadline,
                 "contributed": g.contributed_in(budget.period_start_date)}
                for g in goals
            ],
            flexible_spent=spent,
            today=today,
            period_start=budget.period_start_date,
            period_end=budget.period_end_date,
        )
        plan["top_expenses"] = top
        plan["cash"] = cash
        plan["income_mode"] = IRREGULAR if irregular else MONTHLY
        plan["allowance_days"] = plan["days_left"]
        if irregular:
            plan["received_this_period"] = float(got)
            plan["carried_over"] = float(carry)
            plan["income_rhythm"] = rhythm
            if income <= 0:
                plan["status"] = "WAITING_FOR_INCOME"
            stretch_allowance(plan, rhythm, today)

        h_start, h_end = history_window(today)
        history_txs = _in_currency(self.transaction_repo.get_by_user_between(user_id, h_start, h_end), budget.currency)
        history = analyze_history(history_txs, today)
        forecast_goals(plan["goals"], history, today)
        plan["history"] = history
        plan["suggested_obligations"] = detect_recurring(history_txs, [o.name for o in obligations])
        return plan

    def _income_mode(self, user_id: int) -> str:
        return (self._income_mode_for(user_id) if self._income_mode_for else None) or MONTHLY

    def _actual_income(self, user_id: int, budget, today: date):
        """Money received this period, what is left from the previous one, and the usual payment rhythm."""
        start = budget.period_start_date
        prev_end = start - timedelta(days=1)
        prev_start = prev_end.replace(day=1)
        this_period = _in_currency(self.transaction_repo.get_by_user_between(user_id, start, today), budget.currency)
        last_period = _in_currency(self.transaction_repo.get_by_user_between(user_id, prev_start, prev_end),
                                   budget.currency)
        recent = _in_currency(self.transaction_repo.get_by_user_between(user_id, today - timedelta(days=90), today),
                              budget.currency)
        return received(this_period), carried_over(last_period), income_rhythm(recent, today)

    def has_budget(self, user_id: int) -> bool:
        return self.budget_repo.get_current(user_id) is not None

    def _flexible_spending(self, user_id, budget, obligations, today, exclude_tx_id=None, previous=None):
        period_start, wallet_start = budget.period_start_date, today - timedelta(days=WALLET_LOOKBACK_DAYS)
        period_txs = self.transaction_repo.get_by_user_between(user_id, period_start, today)
        wallet_txs = self.transaction_repo.get_by_user_between(user_id, wallet_start, today)
        if previous is not None:
            period_txs = _swap(period_txs, previous, period_start, today)
            wallet_txs = _swap(wallet_txs, previous, wallet_start, today)
        period_txs = _in_currency(period_txs, budget.currency)
        wallet_txs = _in_currency(wallet_txs, budget.currency)
        return flexible_spending(period_txs, wallet_txs, [o.name for o in obligations], today, exclude_tx_id)

    # ------------------------------------------------------- obligations/goals

    def set_income(self, user_id: int, amount):
        """Change the monthly income (the "monthly budget") of the current budget; the limits follow it the same way
        as with PATCH /budgets/{id} (a custom split keeps its ratios)."""
        budget = self.budget_repo.get_current(user_id)
        if not budget:
            raise NoActiveBudget()
        income = _money(amount)
        with self.uow.transaction():
            budget.reallocate(income, *follow_income(budget, income))
            return self.budget_repo.update(budget)

    def list_obligations(self, user_id: int) -> list[Obligation]:
        return self.plan_repo.list_obligations(user_id)

    def list_goals(self, user_id: int) -> list[Goal]:
        return self.plan_repo.list_goals(user_id)

    def add_obligation(self, user_id: int, name: str, amount) -> Obligation:
        obligation = Obligation(user_id=user_id, name=clip(name, 100), amount=_money(amount))
        with self.uow.transaction():
            return self.plan_repo.add_obligation(obligation)

    def remove_obligation(self, user_id: int, obligation_id: int) -> bool:
        with self.uow.transaction():
            return self.plan_repo.delete_obligation(obligation_id, user_id)

    def remove_goal(self, user_id: int, goal_id: int) -> bool:
        with self.uow.transaction():
            return self.plan_repo.delete_goal(goal_id, user_id)

    def add_goal(self, user_id: int, name: str, target_amount, deadline: Optional[date] = None,
                 saved_amount=0) -> Goal:
        saved = Decimal(str(saved_amount or 0))
        if saved < 0:
            raise ValueError("saved_amount cannot be negative")
        if deadline and deadline <= local_today():
            raise ValueError("deadline must be in the future")
        goal = Goal(
            user_id=user_id, name=clip(name, 100), target_amount=_money(target_amount, MAX_GOAL_AMOUNT),
            saved_amount=saved, deadline=deadline,
        )
        with self.uow.transaction():
            return self.plan_repo.add_goal(goal)

    def log_cash_expense(self, user_id: int, description: str, amount, category=None) -> Transaction:
        cat = BudgetCategory.NEEDS if str(category).upper() == "NEEDS" else BudgetCategory.WANTS
        budget = self.budget_repo.get_current(user_id)
        expense = Transaction(
            user_id=user_id,
            amount=_money(amount),
            currency=budget.currency if budget else "UAH",   # plan counts only the budget currency
            description=(description.strip() or "Cash")[:255],
            category=cat,
            transaction_type=TransactionType.EXPENSE,
            source=TransactionSource.MANUAL,
            payment_method="CASH",
            transaction_date=local_today(),
        )
        with self.uow.transaction():
            saved = self.transaction_repo.add(expense)
            self.uow.after_commit(lambda: self.check_spending_alert(user_id, saved))
            return saved

    def log_income(self, user_id: int, description: str, amount, cash: bool = False) -> Transaction:
        """Money the user says they received ("parents gave me 500")."""
        budget = self.budget_repo.get_current(user_id)
        income = Transaction(
            user_id=user_id,
            amount=_money(amount),
            currency=budget.currency if budget else "UAH",
            description=(description.strip() or "Income")[:255],
            category=BudgetCategory.SAVINGS,   # income rows carry SAVINGS, as the app creates them
            transaction_type=TransactionType.INCOME,
            source=TransactionSource.MANUAL,
            payment_method="CASH" if cash else "CARD",
            transaction_date=local_today(),
        )
        with self.uow.transaction():
            return self.transaction_repo.add(income)

    def contribute(self, user_id: int, goal_id: int, amount) -> Optional[Goal]:
        """Raises NoActiveBudget before saving: contributions belong to a budget period."""
        goal = self.plan_repo.get_goal(goal_id, user_id)
        if not goal:
            return None
        budget = self.budget_repo.get_current(user_id)
        if not budget:
            raise NoActiveBudget()
        before = float(min(goal.saved_amount / goal.target_amount, Decimal("1"))) if goal.target_amount > 0 else 0.0
        goal.contribute(_money(amount), budget.period_start_date)
        with self.uow.transaction():
            saved = self.plan_repo.update_goal(goal)
            self.uow.after_commit(lambda: self._notify_goal(user_id, saved, before))
        return saved

    def _notify_goal(self, user_id: int, goal: Goal, progress_before: float) -> None:
        if not self.notifier or goal.target_amount <= 0:
            return
        after = {
            "progress": float(min(goal.saved_amount / goal.target_amount, Decimal("1"))),
            "name": goal.name,
            "saved_amount": float(goal.saved_amount),
            "target_amount": float(goal.target_amount),
        }
        budget = self.budget_repo.get_current(user_id)
        currency = budget.currency if budget else "UAH"
        alert = goal_alert({"progress": progress_before}, after, currency, self._lang(user_id))
        if alert:
            self._push(user_id, *alert)

    def check_spending_alert(self, user_id: int, transaction, previous: Optional[Transaction] = None) -> None:
        """Push alerts when an expense crosses a threshold (large expense, 80%, 100%)."""
        if not self.notifier:
            return
        is_expense = transaction.transaction_type == TransactionType.EXPENSE
        was_expense = previous is not None and previous.transaction_type == TransactionType.EXPENSE
        if not is_expense and not was_expense:
            return
        large = large_expense_alert(transaction, self._lang(user_id)) if is_expense else None
        if large and (previous is None or large_expense_alert(previous) is None):
            self._push(user_id, *large)
        try:
            if previous is None:
                before = self.get_plan(user_id, exclude_tx_id=transaction.id)
            else:
                before = self.get_plan(user_id, previous=previous)
            after = self.get_plan(user_id)
        except NoActiveBudget:
            return
        alert = spending_alert(before, after, self._lang(user_id))
        if alert:
            self._push(user_id, *alert)

    def _lang(self, user_id: int) -> str:
        """The user's device language when known, else the server default."""
        try:
            lang = self._language_for(user_id) if self._language_for else None
        except Exception:
            lang = None
        return lang if lang in ("uk", "en") else self.default_language

    def _push(self, user_id: int, title: str, body: str) -> None:
        try:
            self.notifier.send_push_notification(str(user_id), title, body)
        except Exception as exc:
            logger.error("plan_push_failed", error=str(exc))
