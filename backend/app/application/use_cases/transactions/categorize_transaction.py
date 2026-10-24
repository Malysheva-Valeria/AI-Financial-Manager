import structlog

from app.domain.interfaces.ai_service import IAIAdvisor
from app.domain.value_objects.budget_category import BudgetCategory

logger = structlog.get_logger()


class CategorizeTransactionUseCase:
    """Pick a 50/30/20 category for a transaction the user did not categorise; NEEDS if the AI cannot."""

    def __init__(self, ai_service: IAIAdvisor):
        self.ai_service = ai_service

    def execute(self, description: str, amount) -> tuple[BudgetCategory, bool]:
        """Returns (category, categorised_by_ai)."""
        try:
            predicted = self.ai_service.predict_category(description=description, amount=float(amount))
        except Exception as exc:
            logger.warning("ai_categorization_failed", error=str(exc))
            predicted = None
        return BudgetCategory.parse(predicted), predicted is not None
