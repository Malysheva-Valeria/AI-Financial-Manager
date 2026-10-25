
from app.application.dto.transaction_dto import CreateTransactionDTO
from app.domain.entities import Transaction
from app.domain.interfaces.repositories import ITransactionRepository
from app.domain.value_objects.budget_category import BudgetCategory
from app.domain.value_objects.payment_method import PaymentMethod
from app.domain.value_objects.transaction_source import TransactionSource
from app.domain.value_objects.transaction_type import TransactionType
from app.shared.helpers import today


class CreateTransactionUseCase:
    def __init__(self, transaction_repo: ITransactionRepository):
        self.transaction_repo = transaction_repo

    async def execute(self, user_id: int, dto: CreateTransactionDTO) -> Transaction:
        """Build and persist a Transaction from the incoming DTO."""
        transaction = Transaction(
            user_id=user_id,
            amount=dto.amount,
            currency=dto.currency,
            description=dto.description or "",
            category=BudgetCategory.parse(dto.category),
            transaction_type=TransactionType.parse(dto.transaction_type),
            source=TransactionSource.parse(dto.source),
            is_ai_categorized=dto.is_ai_categorized,
            transaction_date=dto.transaction_date or today(),
            mono_transaction_id=dto.mono_transaction_id,
            idempotency_key=dto.idempotency_key,
            subcategory=dto.subcategory,
            payment_method=PaymentMethod.resolve(dto.payment_method, dto.source).value,
        )
        return self.transaction_repo.add(transaction)
