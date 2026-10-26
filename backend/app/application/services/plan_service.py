import structlog
from datetime import date, timedelta
from decimal import Decimal
from typing import Optional

from app.application.use_cases.budget.apply_50_30_20_rule import apply_50_30_20
from app.application.use_cases.plan.build_plan import build_plan
from app.application.use_cases.plan.flexible_spending import flexible_spending
from app.application.use_cases.plan.cash import (
    WALLET_LOOKBACK_DAYS,
)
from app.application.use_cases.plan.alerts import goal_alert, spending_alert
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


def _money(raw, maximum: Decimal = MAX_AMOUNT) -> Decimal:
    return Money.positive(raw, maximum=maximum).amount


class PlanService:
    """
    Personal plan: fixed obligations + savings goals + the resulting daily allowance.
    A conversational endpoint lets the AI edit obligations/goals; the numbers are
    always computed by build_plan(), never by the model.
    """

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
    ):
        self.uow = uow
        self.notifier = notifier
        self.default_language = language if language in ("uk", "en") else "uk"
        self._language_for = language_for
        self.plan_repo = plan_repo
        self.budget_repo = budget_repo
        self.transaction_repo = transaction_repo
        self.ai = ai_service

    # ------------------------------------------------------------------ plan

    def get_plan(self, user_id: int, today: Optional[date] = None, exclude_tx_id: Optional[int] = None) -> dict:
        today = today or local_today()
        budget = self.budget_repo.get_current(user_id)
        if not budget:
            raise NoActiveBudget()

        obligations = self.plan_repo.list_obligations(user_id)
        goals = self.plan_repo.list_goals(user_id)
        spent, top, cash = self._flexible_spending(user_id, budget, obligations, today, exclude_tx_id)

        plan = build_plan(
            income=budget.monthly_income,
            currency=budget.currency,
            obligations=[(o.id, o.name, o.amount) for o in obligations],
            goals=[
                {"id": g.id, "name": g.name, "target": g.target_amount,
                 "saved": g.saved_amount, "deadline": g.deadline}
                for g in goals
            ],
            flexible_spent=spent,
            today=today,
            period_start=budget.period_start_date,
            period_end=budget.period_end_date,
        )
        plan["top_expenses"] = top
        plan["cash"] = cash

        h_start, h_end = history_window(today)
        history_txs = self.transaction_repo.get_by_user_between(user_id, h_start, h_end)
        history = analyze_history(history_txs, today)
        forecast_goals(plan["goals"], history, today)
        plan["history"] = history
        plan["suggested_obligations"] = detect_recurring(history_txs, [o.name for o in obligations])
        return plan

    def _flexible_spending(self, user_id, budget, obligations, today, exclude_tx_id=None):
        period_txs = self.transaction_repo.get_by_user_between(user_id, budget.period_start_date, today)
        wallet_txs = self.transaction_repo.get_by_user_between(
            user_id, today - timedelta(days=WALLET_LOOKBACK_DAYS), today
        )
        return flexible_spending(period_txs, wallet_txs, [o.name for o in obligations], today, exclude_tx_id)

    # ------------------------------------------------------- obligations/goals

    def set_income(self, user_id: int, amount):
        """Change the monthly income (the "monthly budget") of the current budget; the 50/30/20 split follows."""
        budget = self.budget_repo.get_current(user_id)
        if not budget:
            raise NoActiveBudget()
        income = _money(amount)
        with self.uow.transaction():
            budget.reallocate(income, *apply_50_30_20(income))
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
        expense = Transaction(
            user_id=user_id,
            amount=_money(amount),
            description=(description.strip() or "Cash")[:255],
            category=cat,
            transaction_type=TransactionType.EXPENSE,
            source=TransactionSource.MANUAL,
            payment_method="CASH",
            transaction_date=local_today(),
        )
        with self.uow.transaction():
            return self.transaction_repo.add(expense)

    def contribute(self, user_id: int, goal_id: int, amount) -> Optional[Goal]:
        goal = self.plan_repo.get_goal(goal_id, user_id)
        if not goal:
            return None
        before = float(min(goal.saved_amount / goal.target_amount, Decimal("1"))) if goal.target_amount > 0 else 0.0
        goal.contribute(_money(amount))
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

    def check_spending_alert(self, user_id: int, transaction) -> None:
        """Call after an expense was saved: pushes if it pushed the month past 80% / 100% of the pool."""
        if not self.notifier or transaction.transaction_type != TransactionType.EXPENSE:
            return
        try:
            before = self.get_plan(user_id, exclude_tx_id=transaction.id)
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
