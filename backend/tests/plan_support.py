"""Builds the plan service together with the chat service that sits on top of it."""
from app.application.services.plan_chat_service import PlanChatService
from app.application.services.plan_service import PlanService
from app.infrastructure.persistence.unit_of_work import SQLAlchemyUnitOfWork
from app.infrastructure.repositories.sqlalchemy_budget_repo import SQLAlchemyBudgetRepository
from app.infrastructure.repositories.sqlalchemy_plan_repo import SQLAlchemyPlanRepository
from app.infrastructure.repositories.sqlalchemy_transaction_repo import SQLAlchemyTransactionRepository


class PlanAndChat:
    """Plan operations and `chat` through one object: what the tests exercised when both lived in one class."""

    def __init__(self, plans: PlanService, chat: PlanChatService):
        self._plans, self._chat = plans, chat

    def chat(self, user_id, message, tone="ACCOUNTANT"):
        return self._chat.chat(user_id, message, tone)

    def __getattr__(self, name):
        return getattr(self._plans, name)


def make_plan_stack(session, ai, plan_repo=None) -> PlanAndChat:
    uow = SQLAlchemyUnitOfWork(session)
    plans = PlanService(plan_repo or SQLAlchemyPlanRepository(session), SQLAlchemyBudgetRepository(session),
                        SQLAlchemyTransactionRepository(session), ai, uow=uow)
    return PlanAndChat(plans, PlanChatService(plans, ai, uow))
