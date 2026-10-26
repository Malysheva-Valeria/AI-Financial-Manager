import json
import re
import threading
from collections import OrderedDict, deque
from datetime import date

import structlog

from app.application.services.plan_service import PlanService, _money
from app.application.use_cases.plan.action_guard import evidenced
from app.application.use_cases.plan.replies import fallback_reply, message_language, purchase_amount
from app.application.use_cases.plan.rule_parser import parse_message
from app.domain.interfaces.ai_service import IAIAdvisor
from app.domain.interfaces.unit_of_work import IUnitOfWork
from app.shared.helpers import fold

logger = structlog.get_logger()

# How the user writes, for the "buddy" tone to echo. Kept only in this process's memory (never stored in the
# database or logged) and only while the user has chosen that tone; at most a few short messages per user.
_STYLE_SAMPLES = 5
_STYLE_USERS = 500
_recent_messages: "OrderedDict[int, deque]" = OrderedDict()
_recent_lock = threading.Lock()


def _style_samples(user_id: int, message: str, tone: str) -> list[str]:
    if tone != "BUDDY":
        return []
    sample = " ".join(message.split())[:200]
    with _recent_lock:
        history = _recent_messages.setdefault(user_id, deque(maxlen=_STYLE_SAMPLES))
        _recent_messages.move_to_end(user_id)
        while len(_recent_messages) > _STYLE_USERS:
            _recent_messages.popitem(last=False)
        samples = list(history) + [sample]
        history.append(sample)
    return samples


_MAY_EDIT = re.compile(r"\d|видал|прибер|скасу|remove|delete|cancel", re.IGNORECASE)


class PlanChatService:
    """
    The conversation with the budget coach. The model never computes money: it extracts edits from the
    message, PlanService validates and applies them and recomputes the plan, and the reply is written
    from the new numbers (by the model, or by the deterministic fallback).
    """

    def __init__(self, plans: PlanService, ai_service: IAIAdvisor, uow: IUnitOfWork):
        self.plans = plans
        self.ai = ai_service
        self.uow = uow

    def chat(self, user_id: int, message: str, tone: str = "ACCOUNTANT") -> dict:
        """
        1) the AI extracts structured edits from the message  2) we validate + apply them
        3) the plan is recomputed  4) the reply is written from the *new* numbers.
        """
        before = self.plans.get_plan(user_id)   # raises NoActiveBudget without a budget
        actions = self._extract_actions(message, before)
        applied, rejected = self._apply_actions(user_id, actions)
        plan = self.plans.get_plan(user_id) if applied else before

        reply = self._write_reply(
            message, {**plan, "tone": tone, "language": message_language(message),
                       "style_samples": _style_samples(user_id, message, tone),
                       "purchase_question": purchase_amount(message) is not None}, applied, rejected)
        return {"reply": reply, "applied": applied, "plan": plan}

    def _extract_actions(self, message: str, plan: dict) -> list[dict]:
        # Every edit needs an amount (or is a removal): a plain question costs no extraction call.
        if not _MAY_EDIT.search(message):
            return []
        # No model available (none configured, or it is cooling down after a failure): fall back to the conservative phrase parser.
        if not self.ai.is_available:
            return parse_message(message, [g["name"] for g in plan.get("goals", [])])
        try:
            raw = self.ai.extract_plan_actions(message, plan)
        except Exception as exc:
            logger.error("plan_extract_failed", error=str(exc))
            return []
        if isinstance(raw, str):
            try:
                raw = json.loads(raw)
            except ValueError:
                return []
        actions = raw.get("actions") if isinstance(raw, dict) else raw
        proposed = [a for a in (actions or []) if isinstance(a, dict)][:5]
        kept = evidenced(proposed, message)
        if len(kept) != len(proposed):
            logger.warning("plan_actions_without_evidence_dropped", dropped=len(proposed) - len(kept))
        return kept

    def _apply_actions(self, user_id: int, actions: list[dict]) -> tuple[list[dict], list[dict]]:
        """Apply the validated edits as one unit: they are all saved, or (on a storage failure) none is.
        An edit that breaks a rule is rejected on its own and does not stop the others."""
        with self.uow.transaction():
            return self._apply_each(user_id, actions)

    def _apply_each(self, user_id: int, actions: list[dict]) -> tuple[list[dict], list[dict]]:
        applied: list[dict] = []
        rejected: list[dict] = []
        for a in actions:
            kind = a.get("type")
            try:
                if kind == "add_obligation":
                    o = self.plans.add_obligation(user_id, str(a["name"]), a["amount"])
                    applied.append({"type": kind, "name": o.name, "amount": float(o.amount)})
                elif kind == "remove_obligation":
                    target = self._find(self.plans.list_obligations(user_id), a.get("name"))
                    if not target or not self.plans.remove_obligation(user_id, target.id):
                        raise ValueError("obligation not found")
                    applied.append({"type": kind, "name": target.name})
                elif kind == "add_goal":
                    deadline = date.fromisoformat(a["deadline"]) if a.get("deadline") else None
                    g = self.plans.add_goal(user_id, str(a["name"]), a["target_amount"], deadline,
                                      a.get("saved_amount") or 0)
                    applied.append({"type": kind, "name": g.name, "target_amount": float(g.target_amount),
                                    "deadline": g.deadline.isoformat() if g.deadline else None})
                elif kind == "remove_goal":
                    target = self._find(self.plans.list_goals(user_id), a.get("name"))
                    if not target or not self.plans.remove_goal(user_id, target.id):
                        raise ValueError("goal not found")
                    applied.append({"type": kind, "name": target.name})
                elif kind == "contribute_goal":
                    target = self._find(self.plans.list_goals(user_id), a.get("name"))
                    if not target:
                        raise ValueError("goal not found")
                    g = self.plans.contribute(user_id, target.id, a["amount"])
                    applied.append({"type": kind, "name": g.name, "amount": float(_money(a["amount"]))})
                elif kind == "set_income":
                    b = self.plans.set_income(user_id, a["amount"])
                    applied.append({"type": kind, "amount": float(b.monthly_income)})
                elif kind == "log_cash_expense":
                    t = self.plans.log_cash_expense(user_id, str(a["description"]), a["amount"], a.get("category"))
                    applied.append({"type": kind, "name": t.description, "amount": float(abs(t.amount))})
                else:
                    continue
            except (KeyError, ValueError, TypeError) as exc:
                logger.warning("plan_action_rejected", action=kind, error=str(exc))
                rejected.append({"type": kind, "reason": str(exc)})
        return applied, rejected

    @staticmethod
    def _find(items, name):
        needle = fold(name)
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
        """The facts are always ours (numbers, verdict, confirmations); the model only adds a line of personality."""
        flavor = None
        # The accountant is formal by nature: a model sentence on top of a verdict or a confirmation only adds noise and
        # latency. It speaks (briefly) when the user is just chatting; the buddy always adds a line of personality.
        factual = bool(plan.get("purchase_question") or applied or rejected)
        wants_line = plan.get("tone") == "BUDDY" or not factual
        try:
            flavor = self.ai.narrate_plan(message, plan, applied, rejected) if wants_line else None
        except Exception as exc:
            logger.error("plan_narrate_failed", error=str(exc))
        facts = fallback_reply(message, plan, applied, rejected, hint=not flavor)
        return f"{flavor} {facts}" if flavor else facts
