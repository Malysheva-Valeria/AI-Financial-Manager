import structlog
from decimal import Decimal
from typing import Optional

from app.infrastructure.external.gemini_ai_service import GeminiAIService
from app.application.services.budget_service import BudgetService
from app.application.use_cases.advisor.validate_purchase import ValidatePurchaseUseCase

logger = structlog.get_logger()


class AdvisorService:
    def __init__(self, ai_service: GeminiAIService, budget_service: BudgetService):
        self.ai = ai_service
        self.budget = budget_service

    def get_advice(self, user_id: int, question: str) -> dict:
        context = self.budget.get_safe_to_spend(user_id)
        advice = self.ai.get_financial_advice(question, context)
        return {
            "advice": advice,
            "safe_to_spend_daily": context["safe_to_spend_daily"] if context else None,
            "currency": context["currency"] if context else "UAH",
        }

    def validate_purchase(self, user_id: int, amount: Decimal) -> Optional[dict]:
        """None if the user has no active budget."""
        return ValidatePurchaseUseCase().execute(amount, self.budget.get_safe_to_spend(user_id))
