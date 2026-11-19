import structlog
from decimal import Decimal
from typing import Optional

from app.domain.interfaces.ai_service import IAIAdvisor
from app.domain.interfaces.unit_of_work import IUnitOfWork
from app.application.services.budget_service import BudgetService
from app.application.use_cases.advisor.generate_advice import GenerateAdviceUseCase
from app.application.use_cases.advisor.validate_purchase import ValidatePurchaseUseCase
from app.application.use_cases.plan.replies import verdict_text

logger = structlog.get_logger()


class AdvisorService:
    def __init__(self, ai_service: IAIAdvisor, budget_service: BudgetService, uow: Optional[IUnitOfWork] = None):
        self.ai = ai_service
        self.uow = uow
        self.budget = budget_service
        self._generate_advice = GenerateAdviceUseCase(ai_service)

    def get_advice(self, user_id: int, question: str, tone: Optional[str] = None) -> dict:
        context = self.budget.get_safe_to_spend(user_id)
        if context and tone:
            context = {**context, "tone": tone}
        if self.uow:
            self.uow.release()   # the budget is loaded: give the connection back before the model call
        return self._generate_advice.execute(question, context)

    def validate_purchase(self, user_id: int, amount: Decimal, tone: str = "ACCOUNTANT",
                          language: str = "uk") -> Optional[dict]:
        """None if the user has no active budget. `comment` is the verdict as one sentence in the user's tone."""
        snapshot = self.budget.get_safe_to_spend(user_id)
        result = ValidatePurchaseUseCase().execute(amount, snapshot)
        if result is not None:
            result["comment"] = verdict_text(
                result["verdict"], result["amount"], result["remaining_month_before"],
                result["safe_to_spend_daily_before"], result["currency"],
                uk=language != "en", tone=tone,
            )
        return result
