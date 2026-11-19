"""Import one Monobank StatementItem as a transaction (amounts in kopecks)."""
from decimal import Decimal
from typing import Callable, Optional

import structlog

from app.application.dto.transaction_dto import CreateTransactionDTO
from app.domain.entities import Transaction
from app.domain.errors import DomainValidationError, DuplicateError
from app.domain.interfaces.repositories import ITransactionRepository
from app.shared.helpers import local_date

logger = structlog.get_logger()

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


# Tracked account is the UAH card; amounts are in its currency.
_ACCOUNT_CURRENCY = "UAH"


def _currency(statement_item: dict) -> str:
    amount = statement_item.get("amount", 0)
    operation_amount = statement_item.get("operationAmount")
    if operation_amount is not None and operation_amount != amount:
        return _ACCOUNT_CURRENCY   # a foreign purchase charged to the card: `amount` is the hryvnia charge
    return _CURRENCY_MAP.get(statement_item.get("currencyCode", 980), _ACCOUNT_CURRENCY)


class SyncBankTransactionsUseCase:
    """Import a statement item; None if already imported or missing an id."""

    def __init__(
        self,
        transaction_repo: ITransactionRepository,
        create_transaction: Callable[..., Transaction],
    ):
        self.transaction_repo = transaction_repo
        self.create_transaction = create_transaction

    def execute(self, user_id: int, statement_item: dict, notify: bool = True) -> Optional[Transaction]:
        """Map a Monobank StatementItem to a transaction and persist it; None if it is a duplicate."""
        mono_id = statement_item.get("id")
        if not mono_id:
            return None

        # Deduplication: deleted rows count too (the id is UNIQUE, and a deleted import must stay deleted)
        if self.transaction_repo.mono_transaction_exists(mono_id):
            return None

        # Amount: Monobank sends kopecks (1/100 of UAH), negative = expense
        amount_units = statement_item.get("amount", 0)
        amount = Decimal(str(amount_units)) / 100  # e.g. -9500 → -95.00
        if amount == 0:
            return None   # zero amount: skip and keep importing

        description = (
            statement_item.get("description")
            or statement_item.get("comment")
            or "Monobank transaction"
        )

        mcc = statement_item.get("mcc", 0)
        category = _mcc_to_category(mcc, amount)
        transaction_type = "INCOME" if amount > 0 else "EXPENSE"

        dto = CreateTransactionDTO(
            amount=amount,
            currency=_currency(statement_item),
            description=description[:255],
            category=category,
            transaction_type=transaction_type,
            source="MONOBANK",
            payment_method=(
                "CASH_WITHDRAWAL" if amount < 0 and mcc in _CASH_WITHDRAWAL_MCCS else "CARD"
            ),
            mono_transaction_id=mono_id,
            transaction_date=local_date(statement_item.get("time", 0)),
            is_ai_categorized=False,
        )

        try:
            return self.create_transaction(user_id=user_id, dto=dto, notify=notify)
        except DuplicateError:   # the webhook and a manual sync imported the same item at the same moment
            return None
        except DomainValidationError as exc:   # one malformed item must not stop the batch or fail the webhook
            logger.warning("bank_item_skipped", mono_id=mono_id, error=str(exc))
            return None
