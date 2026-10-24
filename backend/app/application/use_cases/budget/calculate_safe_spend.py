from datetime import date
from decimal import Decimal
from typing import Optional

from app.domain.interfaces.repositories import IBudgetRepository, ITransactionRepository
from app.domain.value_objects.transaction_type import TransactionType
from app.domain.value_objects.budget_category import BudgetCategory


class CalculateSafeSpendUseCase:
    def __init__(
        self,
        budget_repo: IBudgetRepository,
        transaction_repo: ITransactionRepository,
    ):
        self.budget_repo = budget_repo
        self.transaction_repo = transaction_repo

    def execute(self, user_id: int) -> Optional[dict]:
        """
        Returns safe-to-spend stats for today.
        None if no active budget exists.
        """
        budget = self.budget_repo.get_current(user_id)
        if not budget:
            return None

        today = date.today()
        days_left = max((budget.period_end_date - today).days + 1, 1)

        # Sum EXPENSE transactions in the WANTS category for this budget period
        all_transactions = self.transaction_repo.get_by_user(user_id)
        spent_wants = Decimal("0")
        for t in all_transactions:
            if (
                t.transaction_type == TransactionType.EXPENSE
                and t.category == BudgetCategory.WANTS
                and t.transaction_date is not None
                and budget.period_start_date <= t.transaction_date <= today
            ):
                spent_wants += abs(t.amount)

        remaining_wants = max(budget.wants_allocated - spent_wants, Decimal("0"))
        safe_to_spend_daily = (remaining_wants / days_left).quantize(
            Decimal("0.01")
        )

        return {
            "safe_to_spend_daily": float(safe_to_spend_daily),
            "currency": budget.currency,
            "days_left": days_left,
            "remaining_wants": float(remaining_wants),
        }
