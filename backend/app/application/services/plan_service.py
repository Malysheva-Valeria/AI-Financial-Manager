import json
import re
import structlog
from collections import defaultdict
from datetime import date, timedelta
from decimal import Decimal, InvalidOperation
from typing import Optional

from app.application.use_cases.plan.build_plan import build_plan
from app.application.use_cases.plan.cash import (
    WALLET_LOOKBACK_DAYS,
    is_cash_expense,
    is_withdrawal,
    period_cash_spent,
    wallet,
)
from app.application.use_cases.plan.alerts import goal_alert, spending_alert
from app.application.use_cases.plan.rule_parser import parse_message
from app.application.use_cases.plan.forecast import (
    analyze_history,
    detect_recurring,
    forecast_goals,
    history_window,
)
from app.domain.interfaces.repositories import (
    IBudgetRepository,
    IPlanRepository,
    ITransactionRepository,
)
from app.infrastructure.persistence.plan_model import GoalModel, ObligationModel
from app.infrastructure.persistence.transaction_model import (
    BudgetCategoryEnum,
    TransactionModel,
    TransactionSourceEnum,
    TransactionTypeEnum,
)

logger = structlog.get_logger()

_CYRILLIC = re.compile(r"[а-яіїєґА-ЯІЇЄҐ]")


class NoActiveBudget(Exception):
    """The user has no budget covering today, so there is no income to plan with."""


def _money(raw) -> Decimal:
    try:
        value = Decimal(str(raw)).quantize(Decimal("0.01"))
    except (InvalidOperation, ValueError, TypeError):
        raise ValueError("invalid amount")
    if value <= 0:
        raise ValueError("amount must be positive")
    return value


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
    ):
        self.notifier = notifier
        self.default_language = language if language in ("uk", "en") else "uk"
        self._language_for = language_for
        self.plan_repo = plan_repo
        self.budget_repo = budget_repo
        self.transaction_repo = transaction_repo
        self.ai = ai_service

    # ------------------------------------------------------------------ plan

    def get_plan(self, user_id: int, today: Optional[date] = None, exclude_tx_id: Optional[int] = None) -> dict:
        today = today or date.today()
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
        """
        Everyday spending so far. Excludes savings, payments matching an obligation name and ATM
        withdrawals (cash moves to the wallet); cash spending is estimated by use_cases.plan.cash.
        """
        names = [o.name.lower() for o in obligations]
        spent = Decimal("0")
        by_desc: dict[str, Decimal] = defaultdict(Decimal)
        counts: dict[str, int] = defaultdict(int)
        txs = self.transaction_repo.get_by_user_between(user_id, budget.period_start_date, today)
        if exclude_tx_id is not None:
            txs = [t for t in txs if t.id != exclude_tx_id]
        cash_expenses: list = []
        for t in txs:
            if t.transaction_type != TransactionTypeEnum.EXPENSE or is_withdrawal(t):
                continue
            if t.category == BudgetCategoryEnum.SAVINGS:
                continue
            desc = (t.description or "").strip().lower()
            if any(n and n in desc for n in names):
                continue
            amount = abs(t.amount)
            if is_cash_expense(t):
                cash_expenses.append(t)  # counted via the cash estimate below
                continue
            spent += amount
            key = desc or "—"
            by_desc[key] += amount
            counts[key] += 1

        cash_txs = cash_expenses + [t for t in txs if is_withdrawal(t)]
        period_cash = period_cash_spent(cash_txs, today)
        spent += period_cash["spent"]
        for t in cash_expenses:
            key = (t.description or "").strip().lower() or "—"
            by_desc[key] += abs(t.amount)
            counts[key] += 1
        unlogged_period = max(period_cash["assumed"] - period_cash["logged"], Decimal("0"))
        if unlogged_period > 0:
            by_desc["cash (not logged)"] += unlogged_period
            counts["cash (not logged)"] += 1

        wallet_txs = self.transaction_repo.get_by_user_between(
            user_id, today - timedelta(days=WALLET_LOOKBACK_DAYS), today
        )
        w = wallet(wallet_txs, today)
        cash = {
            "withdrawn_this_period": float(period_cash["withdrawn"]),
            "logged_this_period": float(period_cash["logged"]),
            "unlogged_this_period": float(unlogged_period),
            "on_hand": float(w["on_hand"].quantize(Decimal("0.01"))),
        }
        top = sorted(by_desc.items(), key=lambda kv: kv[1], reverse=True)[:5]
        return spent, [
            {"description": d, "total": float(v), "count": counts[d]} for d, v in top
        ], cash

    # ------------------------------------------------------- obligations/goals

    def add_obligation(self, user_id: int, name: str, amount) -> ObligationModel:
        return self.plan_repo.add_obligation(
            ObligationModel(user_id=user_id, name=name.strip()[:100], amount=_money(amount))
        )

    def add_goal(self, user_id: int, name: str, target_amount, deadline: Optional[date] = None,
                 saved_amount=0) -> GoalModel:
        saved = Decimal(str(saved_amount or 0))
        if saved < 0:
            raise ValueError("saved_amount cannot be negative")
        if deadline and deadline <= date.today():
            raise ValueError("deadline must be in the future")
        return self.plan_repo.add_goal(GoalModel(
            user_id=user_id, name=name.strip()[:100], target_amount=_money(target_amount),
            saved_amount=saved, deadline=deadline,
        ))

    def log_cash_expense(self, user_id: int, description: str, amount, category=None) -> TransactionModel:
        cat = BudgetCategoryEnum.NEEDS if str(category).upper() == "NEEDS" else BudgetCategoryEnum.WANTS
        return self.transaction_repo.add(TransactionModel(
            user_id=user_id,
            amount=_money(amount),
            description=(description.strip() or "Cash")[:255],
            category=cat,
            transaction_type=TransactionTypeEnum.EXPENSE,
            source=TransactionSourceEnum.MANUAL,
            payment_method="CASH",
            transaction_date=date.today(),
        ))

    def contribute(self, user_id: int, goal_id: int, amount) -> Optional[GoalModel]:
        goal = self.plan_repo.get_goal(goal_id, user_id)
        if not goal:
            return None
        before = float(min(goal.saved_amount / goal.target_amount, Decimal("1"))) if goal.target_amount > 0 else 0.0
        goal.saved_amount = goal.saved_amount + _money(amount)
        saved = self.plan_repo.update_goal(goal)
        self._notify_goal(user_id, saved, before)
        return saved

    def _notify_goal(self, user_id: int, goal: GoalModel, progress_before: float) -> None:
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
        if not self.notifier or transaction.transaction_type != TransactionTypeEnum.EXPENSE:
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

    # --------------------------------------------------------------- chat

    def chat(self, user_id: int, message: str) -> dict:
        """
        1) the AI extracts structured edits from the message  2) we validate + apply them
        3) the plan is recomputed  4) the reply is written from the *new* numbers.
        """
        budget_exists = self.budget_repo.get_current(user_id) is not None
        if not budget_exists:
            raise NoActiveBudget()

        before = self.get_plan(user_id)
        actions = self._extract_actions(message, before)
        applied, rejected = self._apply_actions(user_id, actions)
        plan = self.get_plan(user_id) if applied else before

        reply = self._write_reply(message, plan, applied, rejected)
        return {"reply": reply, "applied": applied, "plan": plan}

    def _extract_actions(self, message: str, plan: dict) -> list[dict]:
        # No AI configured (no Gemini key): fall back to the conservative phrase parser.
        if getattr(self.ai, "client", True) is None:
            return parse_message(message, [g["name"] for g in plan.get("goals", [])])
        extractor = getattr(self.ai, "extract_plan_actions", None)
        if not extractor:
            return []
        try:
            raw = extractor(message, plan)
        except Exception as exc:
            logger.error("plan_extract_failed", error=str(exc))
            return []
        if isinstance(raw, str):
            try:
                raw = json.loads(raw)
            except ValueError:
                return []
        actions = raw.get("actions") if isinstance(raw, dict) else raw
        return [a for a in (actions or []) if isinstance(a, dict)][:5]

    def _apply_actions(self, user_id: int, actions: list[dict]) -> tuple[list[dict], list[dict]]:
        applied: list[dict] = []
        rejected: list[dict] = []
        for a in actions:
            kind = a.get("type")
            try:
                if kind == "add_obligation":
                    o = self.add_obligation(user_id, str(a["name"]), a["amount"])
                    applied.append({"type": kind, "name": o.name, "amount": float(o.amount)})
                elif kind == "remove_obligation":
                    target = self._find(self.plan_repo.list_obligations(user_id), a.get("name"))
                    if not target or not self.plan_repo.delete_obligation(target.id, user_id):
                        raise ValueError("obligation not found")
                    applied.append({"type": kind, "name": target.name})
                elif kind == "add_goal":
                    deadline = date.fromisoformat(a["deadline"]) if a.get("deadline") else None
                    g = self.add_goal(user_id, str(a["name"]), a["target_amount"], deadline,
                                      a.get("saved_amount") or 0)
                    applied.append({"type": kind, "name": g.name, "target_amount": float(g.target_amount),
                                    "deadline": g.deadline.isoformat() if g.deadline else None})
                elif kind == "remove_goal":
                    target = self._find(self.plan_repo.list_goals(user_id), a.get("name"))
                    if not target or not self.plan_repo.delete_goal(target.id, user_id):
                        raise ValueError("goal not found")
                    applied.append({"type": kind, "name": target.name})
                elif kind == "contribute_goal":
                    target = self._find(self.plan_repo.list_goals(user_id), a.get("name"))
                    if not target:
                        raise ValueError("goal not found")
                    g = self.contribute(user_id, target.id, a["amount"])
                    applied.append({"type": kind, "name": g.name, "amount": float(_money(a["amount"]))})
                elif kind == "log_cash_expense":
                    t = self.log_cash_expense(user_id, str(a["description"]), a["amount"], a.get("category"))
                    applied.append({"type": kind, "name": t.description, "amount": float(abs(t.amount))})
                else:
                    continue
            except (KeyError, ValueError, TypeError) as exc:
                logger.warning("plan_action_rejected", action=kind, error=str(exc))
                rejected.append({"type": kind, "reason": str(exc)})
        return applied, rejected

    @staticmethod
    def _find(items, name):
        needle = str(name or "").strip().lower()
        if not needle:
            return None
        for item in items:
            if item.name.lower() == needle:
                return item
        for item in items:
            if needle in item.name.lower() or item.name.lower() in needle:
                return item
        return None

    def _write_reply(self, message: str, plan: dict, applied: list[dict], rejected: list[dict]) -> str:
        writer = getattr(self.ai, "narrate_plan", None)
        if writer:
            try:
                text = writer(message, plan, applied, rejected)
                if text:
                    return text
            except Exception as exc:
                logger.error("plan_narrate_failed", error=str(exc))
        return self.fallback_reply(message, plan, applied, rejected)

    # Deterministic reply used when Gemini is unavailable.
    @staticmethod
    def fallback_reply(message: str, plan: dict, applied: list[dict], rejected: list[dict]) -> str:
        uk = bool(_CYRILLIC.search(message))
        cur = plan["currency"]
        parts: list[str] = []
        if applied:
            parts.append(("Записав зміни: " if uk else "Saved: ") +
                         ", ".join(a["name"] for a in applied) + ".")
        if rejected:
            parts.append("Не вдалося застосувати частину змін." if uk
                         else "Some changes could not be applied.")

        if plan["status"] == "OBLIGATIONS_EXCEED_INCOME":
            parts.append("Обов'язкові платежі перевищують дохід — їх треба переглянути." if uk
                         else "Your fixed obligations exceed your income — they need a review.")
        elif plan["status"] == "OVERSPENT":
            parts.append(f"Ви вже перевитратили місячний ліміт на {abs(plan['remaining_pool']):.0f} {cur}." if uk
                         else f"You have overspent this month's pool by {abs(plan['remaining_pool']):.0f} {cur}.")
        else:
            parts.append(f"Можна витрачати близько {plan['daily_allowance']:.0f} {cur} на день." if uk
                         else f"You can spend about {plan['daily_allowance']:.0f} {cur} per day.")

        for g in plan["goals"]:
            if g["remaining"] <= 0:
                continue
            if uk:
                s = f"«{g['name']}»: відкладайте {g['monthly_contribution']:.0f} {cur}/міс"
                if not g["feasible"] and g["achievable_by"]:
                    s += f" — на цей темп ціль буде досягнута до {g['achievable_by']}"
            else:
                s = f"'{g['name']}': set aside {g['monthly_contribution']:.0f} {cur}/month"
                if not g["feasible"] and g["achievable_by"]:
                    s += f" — at this pace the goal is reached by {g['achievable_by']}"
            parts.append(s + ".")
            fc = g.get("forecast") or {}
            if fc.get("realistic_date"):
                parts.append((f"За вашим реальним темпом накопичень (за даними банку) це буде близько {fc['realistic_date']}."
                              if uk else
                              f"At your actual saving pace (from your bank data) that would be around {fc['realistic_date']}."))
            elif plan.get("history"):
                parts.append("Зараз ви витрачаєте більше, ніж заробляєте, тож накопичити не вдається — потрібно скоротити витрати."
                             if uk else
                             "You currently spend more than you earn, so saving isn't happening yet — expenses need to come down.")
        cash = plan.get("cash") or {}
        if cash.get("unlogged_this_period", 0) > 0:
            parts.append((f"Ви зняли готівку, але записали лише частину витрат: ще ~{cash['unlogged_this_period']:.0f} {cur} "
                          "вважаю витраченими. Розкажіть, на що пішла готівка." if uk else
                          f"You withdrew cash but logged only part of it: ~{cash['unlogged_this_period']:.0f} {cur} "
                          "is assumed spent. Tell me what the cash went on."))
        if plan["top_expenses"]:
            t = plan["top_expenses"][0]
            parts.append((f"Найбільше йде на «{t['description']}» ({t['total']:.0f} {cur}) — тут найлегше заощадити."
                          if uk else
                          f"Most of your spending goes to '{t['description']}' ({t['total']:.0f} {cur}) — easiest place to cut."))
        return " ".join(parts)
