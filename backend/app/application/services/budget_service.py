import structlog
from decimal import Decimal
from datetime import date
from typing import Optional

from app.domain.interfaces.repositories import IBudgetRepository, ITransactionRepository
from app.infrastructure.persistence.budget_model import BudgetModel
from app.application.use_cases.budget.create_budget import CreateBudgetUseCase
from app.application.use_cases.budget.calculate_safe_spend import CalculateSafeSpendUseCase
from app.application.use_cases.budget.apply_50_30_20_rule import apply_50_30_20

logger = structlog.get_logger()


def _to_response_dict(b: BudgetModel) -> dict:
    return {
        "id": str(b.id),
        "user_id": str(b.user_id),
        "monthly_income": float(b.monthly_income),
        "currency": b.currency,
        "allocated_needs": float(b.needs_allocated),
        "allocated_wants": float(b.wants_allocated),
        "allocated_savings": float(b.savings_allocated),
        "period_start_date": b.period_start_date.isoformat(),
        "period_end_date": b.period_end_date.isoformat(),
        "created_at": b.created_at.isoformat(),
        "updated_at": b.created_at.isoformat(),
    }


class BudgetService:
    """Orchestrates budget use cases."""

    def __init__(
        self,
        budget_repo: IBudgetRepository,
        transaction_repo: ITransactionRepository,
    ):
        self.budget_repo = budget_repo
        self.transaction_repo = transaction_repo
        self._create_uc = CreateBudgetUseCase(budget_repo)
        self._safe_spend_uc = CalculateSafeSpendUseCase(budget_repo, transaction_repo)

    def create_budget(
        self,
        user_id: int,
        monthly_income: Decimal,
        currency: str,
        period_start_date: date,
        period_end_date: date,
    ) -> dict:
        budget = self._create_uc.execute(
            user_id=user_id,
            monthly_income=monthly_income,
            currency=currency,
            period_start_date=period_start_date,
            period_end_date=period_end_date,
        )
        return _to_response_dict(budget)

    def get_current_budget(self, user_id: int) -> Optional[dict]:
        budget = self.budget_repo.get_current(user_id)
        return _to_response_dict(budget) if budget else None

    def list_budgets(self, user_id: int) -> list[dict]:
        return [_to_response_dict(b) for b in self.budget_repo.list_by_user(user_id)]

    def get_budget_by_id(self, budget_id: int, user_id: int) -> Optional[dict]:
        budget = self.budget_repo.get_by_id(budget_id, user_id)
        return _to_response_dict(budget) if budget else None

    def update_income(self, budget_id: int, user_id: int, new_income: Decimal) -> Optional[dict]:
        budget = self.budget_repo.get_by_id(budget_id, user_id)
        if not budget:
            return None
        budget.monthly_income = new_income
        budget.needs_allocated, budget.wants_allocated, budget.savings_allocated = (
            apply_50_30_20(new_income)
        )
        saved = self.budget_repo.update(budget)
        return _to_response_dict(saved)

    def get_safe_to_spend(self, user_id: int) -> Optional[dict]:
        return self._safe_spend_uc.execute(user_id)

    async def update_budget_calculations(self, user_id: int, amount: float, category: str) -> None:
        """Called by TransactionService after each transaction — no-op here, calculations are dynamic."""
        logger.debug("budget_recalc_triggered", user_id=user_id, category=category, amount=amount)
