from datetime import date
from typing import Optional

from app.domain.interfaces.repositories import ITransactionRepository
from app.domain.entities import Transaction
from app.domain.value_objects.budget_category import BudgetCategory


class ListTransactionsUseCase:
    def __init__(self, transaction_repo: ITransactionRepository):
        self.transaction_repo = transaction_repo

    async def execute(
        self, user_id: int, page: int, per_page: int,
        start: Optional[date] = None, end: Optional[date] = None,
        category: Optional[BudgetCategory] = None,
    ) -> tuple[list[Transaction], int]:
        """Return one page of non-deleted transactions for the user (newest
        first) plus the total count, paginated at the SQL level."""
        offset = (page - 1) * per_page
        items = self.transaction_repo.get_by_user_page(
            user_id=user_id, offset=offset, limit=per_page, start=start, end=end,
            category=category,
        )
        total = self.transaction_repo.count_by_user(user_id=user_id, start=start, end=end, category=category)
        return items, total
