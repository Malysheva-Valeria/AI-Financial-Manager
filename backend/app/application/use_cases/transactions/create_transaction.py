from datetime import date

from app.domain.interfaces.repositories import ITransactionRepository
from app.infrastructure.persistence.transaction_model import (
    TransactionModel,
    TransactionTypeEnum,
    TransactionSourceEnum,
    BudgetCategoryEnum,
)


_SOURCE_MAP = {
    "CASH_MANUAL": TransactionSourceEnum.MANUAL,
    "CARD_AUTO": TransactionSourceEnum.MONOBANK,
    "MANUAL": TransactionSourceEnum.MANUAL,
    "MONOBANK": TransactionSourceEnum.MONOBANK,
}

_CATEGORY_MAP = {
    "NEEDS": BudgetCategoryEnum.NEEDS,
    "WANTS": BudgetCategoryEnum.WANTS,
    "SAVINGS": BudgetCategoryEnum.SAVINGS,
}


PAYMENT_METHODS = ("CARD", "CASH", "CASH_WITHDRAWAL")


def resolve_payment_method(data: dict) -> str:
    """Explicit payment_method wins; legacy source CASH_MANUAL means cash; otherwise card."""
    explicit = str(data.get("payment_method") or "").upper()
    if explicit in PAYMENT_METHODS:
        return explicit
    return "CASH" if str(data.get("source", "")).upper() == "CASH_MANUAL" else "CARD"


class CreateTransactionUseCase:
    def __init__(self, transaction_repo: ITransactionRepository):
        self.transaction_repo = transaction_repo

    async def execute(self, transaction_data: dict) -> TransactionModel:
        """
        Build and persist a TransactionModel from the incoming dict.
        Expected keys: user_id, amount, description, transaction_type,
                       category, currency, source, transaction_date (optional).
        """
        raw_type = str(transaction_data.get("transaction_type", "EXPENSE")).upper()
        transaction_type = (
            TransactionTypeEnum.INCOME
            if raw_type == "INCOME"
            else TransactionTypeEnum.EXPENSE
        )

        raw_category = str(transaction_data.get("category", "NEEDS")).upper()
        category = _CATEGORY_MAP.get(raw_category, BudgetCategoryEnum.NEEDS)

        raw_source = str(transaction_data.get("source", "MANUAL")).upper()
        source = _SOURCE_MAP.get(raw_source, TransactionSourceEnum.MANUAL)

        transaction_date = transaction_data.get("transaction_date") or date.today()

        model = TransactionModel(
            user_id=int(transaction_data["user_id"]),
            amount=transaction_data["amount"],
            currency=str(transaction_data.get("currency", "UAH")).upper(),
            description=transaction_data.get("description") or "",
            category=category,
            transaction_type=transaction_type,
            source=source,
            is_ai_categorized=bool(transaction_data.get("is_ai_categorized", False)),
            transaction_date=transaction_date,
            mono_transaction_id=transaction_data.get("mono_transaction_id"),
            payment_method=resolve_payment_method(transaction_data),
        )

        return self.transaction_repo.add(model)
