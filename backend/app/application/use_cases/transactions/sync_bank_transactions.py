"""
SyncBankTransactionsUseCase — processes a single Monobank StatementItem
received via webhook and persists it as a transaction.

Monobank sends amounts in minimal currency units (kopecks for UAH),
negative values for expenses and positive for income.
"""
from decimal import Decimal
from datetime import datetime, timezone
from typing import Optional

from app.domain.interfaces.repositories import ITransactionRepository
from app.application.services.transaction_service import TransactionService

_CURRENCY_MAP: dict[int, str] = {
    980: "UAH",
    840: "USD",
    978: "EUR",
    826: "GBP",
    985: "PLN",
}

# MCC ranges → budget category; first match wins
_MCC_RULES: list[tuple[range, str]] = [
    (range(5411, 5500), "NEEDS"),   # Grocery / food stores
    (range(5900, 5946), "WANTS"),   # Shopping
    (range(5812, 5815), "WANTS"),   # Restaurants / cafes
    (range(4111, 4132), "NEEDS"),   # Local commuter / suburban transit
    (range(5122, 5123), "NEEDS"),   # Pharmacy / drugs
    (range(7011, 7012), "WANTS"),   # Hotels / lodging
    (range(7941, 7998), "WANTS"),   # Entertainment / sports
]


# MCC 6010 / 6011: manual / ATM cash disbursement
_CASH_WITHDRAWAL_MCCS = (6010, 6011)


def _mcc_to_category(mcc: int, amount: Decimal) -> str:
    if amount > 0:
        return "SAVINGS"
    for mcc_range, category in _MCC_RULES:
        if mcc in mcc_range:
            return category
    return "NEEDS"


class SyncBankTransactionsUseCase:
    """
    Processes a single Monobank webhook statement item.

    Returns the created transaction dict (same shape as TransactionResponse),
    or None if the item is a duplicate.
    """

    def __init__(
        self,
        transaction_repo: ITransactionRepository,
        transaction_service: TransactionService,
    ):
        self.transaction_repo = transaction_repo
        self.transaction_service = transaction_service

    async def execute(
        self,
        user_id: int,
        statement_item: dict,
    ) -> Optional[dict]:
        """
        Map a Monobank StatementItem to a transaction and persist it.

        Returns None if the item has already been processed (duplicate).
        """
        mono_id = statement_item.get("id")
        if not mono_id:
            return None

        # Deduplication check
        if self.transaction_repo.get_by_mono_transaction_id(mono_id):
            return None

        # Amount: Monobank sends kopecks (1/100 of UAH), negative = expense
        amount_units = statement_item.get("amount", 0)
        amount = Decimal(str(amount_units)) / 100  # e.g. -9500 → -95.00

        currency_code = statement_item.get("currencyCode", 980)
        currency = _CURRENCY_MAP.get(currency_code, "UAH")

        description = (
            statement_item.get("description")
            or statement_item.get("comment")
            or "Monobank transaction"
        )

        mcc = statement_item.get("mcc", 0)
        category = _mcc_to_category(mcc, amount)
        transaction_type = "INCOME" if amount > 0 else "EXPENSE"

        time_unix = statement_item.get("time", 0)
        transaction_date = datetime.fromtimestamp(time_unix, tz=timezone.utc).date()

        transaction_data = {
            "amount": amount,
            "currency": currency,
            "description": description[:255],
            "category": category,
            "transaction_type": transaction_type,
            "source": "MONOBANK",
            "payment_method": (
                "CASH_WITHDRAWAL" if amount < 0 and mcc in _CASH_WITHDRAWAL_MCCS else "CARD"
            ),
            "mono_transaction_id": mono_id,
            "transaction_date": transaction_date,
            "is_ai_categorized": False,
        }

        return await self.transaction_service.create_transaction(
            user_id=user_id,
            transaction_data=transaction_data,
        )
