from typing import Optional

from app.application.dto.transaction_dto import UpdateTransactionDTO
from app.domain.entities import Transaction
from app.domain.interfaces.repositories import ITransactionRepository
from app.domain.value_objects.budget_category import BudgetCategory


class UpdateTransactionUseCase:
    def __init__(self, transaction_repo: ITransactionRepository):
        self.transaction_repo = transaction_repo

    def execute(self, transaction_id: int, user_id: int, dto: UpdateTransactionDTO) -> Optional[Transaction]:
        """Apply the user's edits; None if the transaction does not exist or is not theirs."""
        transaction = self.transaction_repo.get_by_id(transaction_id, user_id)
        if transaction is None:
            return None
        transaction.apply_user_edit(
            amount=dto.amount,
            description=dto.description,
            category=BudgetCategory.parse(dto.category, default=transaction.category) if dto.category else None,
            payment_method=str(dto.payment_method).upper() if dto.payment_method else None,
            transaction_date=dto.transaction_date,
            subcategory=dto.subcategory,
        )
        return self.transaction_repo.update(transaction)
