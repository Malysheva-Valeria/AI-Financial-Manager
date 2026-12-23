import json
import re
import threading
from collections import OrderedDict, deque
from datetime import date

import structlog

from app.application.services.plan_service import PlanService, _money
from app.application.use_cases.plan.action_guard import evidenced, item_named, target_mentioned
from app.application.use_cases.plan.replies import (
    fallback_reply, follow_up_amount, message_language, purchase_amount,
)
from app.application.use_cases.plan.rule_parser import parse_message
from app.domain.entities import ChatMessage
from app.domain.interfaces.ai_service import IAIAdvisor
from app.domain.interfaces.repositories import IChatHistoryRepository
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


HISTORY_LIMIT = 500      # stored lines per user; older ones are deleted
CONTEXT_MESSAGES = 10    # recent lines the advisor sees with a new message


def _last_purchase_total(previous: list[ChatMessage]):
    """Running total of the purchase question the advisor answered last, if its last reply was one."""
    last_reply = next((m for m in reversed(previous) if m.role == "assistant"), None)
    if last_reply is None or not last_reply.meta:
        return None
    return last_reply.meta.get("purchase_total")


_MAY_EDIT = re.compile(r"\d|видал|прибер|скасу|remove|delete|cancel", re.IGNORECASE)


class PlanChatService:
    """Budget coach chat: the model extracts edits, PlanService applies them,
    and the reply is built from the recomputed plan."""

    def __init__(self, plans: PlanService, ai_service: IAIAdvisor, uow: IUnitOfWork,
                 history: IChatHistoryRepository | None = None):
        self.plans = plans
        self.ai = ai_service
        self.uow = uow
        self.history = history

    def chat(self, user_id: int, message: str, tone: str = "ACCOUNTANT") -> dict:
        """Extract edits, apply them, recompute the plan and reply; the exchange is saved to the history."""
        before = self.plans.get_plan(user_id)   # raises NoActiveBudget without a budget
        previous = self.history.page(user_id, CONTEXT_MESSAGES) if self.history else []
        purchase = self._purchase(message, previous)
        actions = [] if purchase and purchase.get("previous") is not None else self._extract_actions(message, before)
        applied, rejected = self._apply_actions(user_id, actions, message)
        plan = self.plans.get_plan(user_id) if applied else before

        reply = self._write_reply(
            message, {**plan, "tone": tone, "language": message_language(message),
                       "style_samples": _style_samples(user_id, message, tone),
                       "conversation": [{"role": m.role, "text": m.text[:300]} for m in previous[-6:]],
                       "purchase": purchase, "purchase_question": purchase is not None}, applied, rejected)
        self._remember(user_id, message, reply, purchase)
        return {"reply": reply, "applied": applied, "plan": plan}

    @staticmethod
    def _purchase(message: str, previous: list[ChatMessage]) -> dict | None:
        """The purchase being asked about; "and also X for N" adds to the previous question's total."""
        last_total = _last_purchase_total(previous)
        extra = follow_up_amount(message)
        if last_total is not None and extra:
            return {"amount": float(last_total) + extra, "previous": float(last_total)}
        amount = purchase_amount(message)
        return {"amount": amount} if amount else None

    def _remember(self, user_id: int, message: str, reply: str, purchase: dict | None) -> None:
        if self.history is None:
            return
        try:
            with self.uow.transaction():
                self.history.add(ChatMessage(user_id=user_id, role="user", text=message))
                self.history.add(ChatMessage(user_id=user_id, role="assistant", text=reply,
                                             meta={"purchase_total": purchase["amount"]} if purchase else None))
                self.history.trim(user_id, HISTORY_LIMIT)
        except Exception as exc:   # the answer matters more than its copy in the history
            logger.error("advisor_history_save_failed", error=str(exc))

    def messages(self, user_id: int, limit: int = 50, before_id: int | None = None) -> list[ChatMessage]:
        return self.history.page(user_id, limit, before_id) if self.history else []

    def clear(self, user_id: int) -> None:
        if self.history is not None:
            with self.uow.transaction():
                self.history.clear(user_id)

    def _extract_actions(self, message: str, plan: dict) -> list[dict]:
        # Every edit needs an amount (or is a removal): a plain question costs no extraction call.
        if not _MAY_EDIT.search(message):
            return []
        # No model available (none configured, or it is cooling down after a failure): fall back to the conservative phrase parser.
        if not self.ai.is_available:
            return parse_message(message, [g["name"] for g in plan.get("goals", [])])
        self.uow.release()   # do not hold a DB connection during the model call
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

    def _apply_actions(self, user_id: int, actions: list[dict], message: str) -> tuple[list[dict], list[dict]]:
        """Apply the validated edits as one unit: they are all saved, or (on a storage failure) none is.
        An edit that breaks a rule is rejected on its own and does not stop the others."""
        with self.uow.transaction():
            return self._apply_each(user_id, actions, message)

    def _target(self, items, action: dict, message: str, named_items=()):
        """Resolve the existing item an action targets; the user must name it in full."""
        target = self._find(items, action.get("name"))
        if target is None or not target_mentioned(target.name, message):
            return None
        known = {(type(i), i.id): i for i in named_items}
        known.update({(type(i), i.id): i for i in items})
        named = item_named(target, list(known.values()), message)
        if named is None:
            return None
        return next((i for i in items if type(i) is type(named) and i.id == named.id), None)

    def _apply_each(self, user_id: int, actions: list[dict], message: str) -> tuple[list[dict], list[dict]]:
        applied: list[dict] = []
        rejected: list[dict] = []
        before: list = []
        if any(a.get("type") in ("remove_obligation", "remove_goal", "contribute_goal") for a in actions):
            before = [*self.plans.list_goals(user_id), *self.plans.list_obligations(user_id)]
        for a in actions:
            kind = a.get("type")
            try:
                if kind == "add_obligation":
                    o = self.plans.add_obligation(user_id, str(a["name"]), a["amount"])
                    applied.append({"type": kind, "name": o.name, "amount": float(o.amount)})
                elif kind == "remove_obligation":
                    target = self._target(self.plans.list_obligations(user_id), a, message, before)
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
                    target = self._target(self.plans.list_goals(user_id), a, message, before)
                    if not target or not self.plans.remove_goal(user_id, target.id):
                        raise ValueError("goal not found")
                    applied.append({"type": kind, "name": target.name})
                elif kind == "contribute_goal":
                    target = self._target(self.plans.list_goals(user_id), a, message, before)
                    if not target:
                        raise ValueError("goal not found")
                    g = self.plans.contribute(user_id, target.id, a["amount"])
                    applied.append({"type": kind, "name": g.name, "amount": float(_money(a["amount"]))})
                elif kind == "set_income":
                    b = self.plans.set_income(user_id, a["amount"])
                    applied.append({"type": kind, "amount": float(b.monthly_income)})
                elif kind == "log_income":
                    t = self.plans.log_income(user_id, str(a.get("description") or ""), a["amount"],
                                              cash=bool(a.get("cash")))
                    applied.append({"type": kind, "name": t.description, "amount": float(abs(t.amount))})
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
        """Exact name match first, else the single item containing the given name."""
        needle = fold(name)
        if not needle:
            return None
        exact = [i for i in items if fold(i.name) == needle]
        if exact:
            return exact[0]
        if len(needle) < 3:
            return None
        partial = [i for i in items if needle in fold(i.name)]
        return partial[0] if len(partial) == 1 else None

    def _write_reply(self, message: str, plan: dict, applied: list[dict], rejected: list[dict]) -> str:
        """The facts are always ours (numbers, verdict, confirmations); the model only adds a line of personality."""
        flavor = None
        # The accountant is formal by nature: a model sentence on top of a verdict or a confirmation only adds noise and
        # latency. It speaks (briefly) when the user is just chatting; the buddy always adds a line of personality.
        factual = bool(plan.get("purchase_question") or applied or rejected)
        wants_line = plan.get("tone") == "BUDDY" or not factual
        if wants_line:
            self.uow.release()
        try:
            flavor = self.ai.narrate_plan(message, plan, applied, rejected) if wants_line else None
        except Exception as exc:
            logger.error("plan_narrate_failed", error=str(exc))
        facts = fallback_reply(message, plan, applied, rejected, hint=not flavor)
        return f"{flavor} {facts}" if flavor else facts
