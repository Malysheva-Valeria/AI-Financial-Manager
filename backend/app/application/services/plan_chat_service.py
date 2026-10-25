import json
from datetime import date

import structlog

from app.application.services.plan_service import PlanService, _money
from app.application.use_cases.plan.replies import fallback_reply
from app.application.use_cases.plan.rule_parser import parse_message
from app.domain.interfaces.ai_service import IAIAdvisor
from app.domain.interfaces.unit_of_work import IUnitOfWork
from app.shared.helpers import fold

logger = structlog.get_logger()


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

        reply = self._write_reply(message, {**plan, "tone": tone}, applied, rejected)
        return {"reply": reply, "applied": applied, "plan": plan}

    def _extract_actions(self, message: str, plan: dict) -> list[dict]:
        # No AI configured (no Gemini key): fall back to the conservative phrase parser.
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
        return [a for a in (actions or []) if isinstance(a, dict)][:5]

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
        try:
            text = self.ai.narrate_plan(message, plan, applied, rejected)
            if text:
                return text
        except Exception as exc:
            logger.error("plan_narrate_failed", error=str(exc))
        return fallback_reply(message, plan, applied, rejected)
