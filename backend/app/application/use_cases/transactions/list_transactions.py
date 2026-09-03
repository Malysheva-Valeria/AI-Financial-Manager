from app.domain.interfaces.repositories import ITransactionRepository
from app.infrastructure.persistence.transaction_model import TransactionModel


class ListTransactionsUseCase:
    def __init__(self, transaction_repo: ITransactionRepository):
        self.transaction_repo = transaction_repo

    async def execute(self, user_id: int) -> list[TransactionModel]:
        """Return all non-deleted transactions for the user, newest first."""
        return self.transaction_repo.get_by_user(user_id=user_id)
