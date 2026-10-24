import structlog
from decimal import Decimal
from typing import Optional

from app.domain.interfaces.ai_service import IAIAdvisor
from app.application.services.budget_service import BudgetService
from app.application.use_cases.advisor.generate_advice import GenerateAdviceUseCase
from app.application.use_cases.advisor.validate_purchase import ValidatePurchaseUseCase

logger = structlog.get_logger()


class AdvisorService:
    def __init__(self, ai_service: IAIAdvisor, budget_service: BudgetService):
        self.ai = ai_service
        self.budget = budget_service
        self._generate_advice = GenerateAdviceUseCase(ai_service)

    def get_advice(self, user_id: int, question: str) -> dict:
        context = self.budget.get_safe_to_spend(user_id)
        return self._generate_advice.execute(question, context)

    def validate_purchase(self, user_id: int, amount: Decimal) -> Optional[dict]:
        """None if the user has no active budget."""
        return ValidatePurchaseUseCase().execute(amount, self.budget.get_safe_to_spend(user_id))
