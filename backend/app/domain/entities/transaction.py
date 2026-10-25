"""Transaction entity: one income or expense of a user."""
from dataclasses import dataclass, field
from datetime import date, datetime
from decimal import Decimal
from typing import Optional

from app.domain.entities._common import to_decimal, utcnow
from app.domain.value_objects.money import MAX_AMOUNT
from app.domain.value_objects.budget_category import BudgetCategory
from app.domain.value_objects.payment_method import PaymentMethod
from app.domain.value_objects.transaction_source import TransactionSource
from app.domain.value_objects.transaction_type import TransactionType
from app.domain.errors import DomainValidationError


MAX_SUBCATEGORY_LENGTH = 40


@dataclass(eq=False)
class Transaction:
    user_id: int
    amount: Decimal
    description: str
    category: BudgetCategory
    transaction_type: TransactionType
    id: Optional[int] = None
    currency: str = "UAH"
    source: TransactionSource = TransactionSource.MANUAL
    is_ai_categorized: bool = False
    payment_method: str = PaymentMethod.CARD.value
    transaction_date: Optional[date] = None
    mono_transaction_id: Optional[str] = None
    idempotency_key: Optional[str] = None
    subcategory: Optional[str] = None   # free label under the 50/30/20 bucket: "groceries", "transport"...
    created_at: datetime = field(default_factory=utcnow)
    deleted_at: Optional[datetime] = None

    def __post_init__(self) -> None:
        self.validate()

    def validate(self) -> None:
        self.amount = to_decimal(self.amount)
        if self.amount == 0:
            raise DomainValidationError("Amount cannot be zero")
        if abs(self.amount) > MAX_AMOUNT:
            raise DomainValidationError(f"Amount must not exceed {MAX_AMOUNT:,.2f}")
        self.description = (self.description or "").strip()
        self.currency = (self.currency or "").strip().upper()
        self.subcategory = (self.subcategory or "").strip().lower()[:MAX_SUBCATEGORY_LENGTH] or None
        if len(self.currency) != 3:
            raise DomainValidationError("Currency must be a 3-letter ISO 4217 code")

    @property
    def is_bank_import(self) -> bool:
        return self.mono_transaction_id is not None

    def apply_user_edit(
        self,
        *,
        amount=None,
        description: Optional[str] = None,
        category: Optional[BudgetCategory] = None,
        payment_method: Optional[str] = None,
        transaction_date: Optional[date] = None,
        subcategory: Optional[str] = None,
    ) -> None:
        """
        Apply the changes a user may make; None means "leave as is".
        Bank-imported rows mirror the statement, so their amount and date stay as imported.
        """
        if amount is not None and not self.is_bank_import:
            self.amount = amount
        if description is not None:
            self.description = description
        if category is not None:
            self.category = category
        if subcategory is not None:
            self.subcategory = subcategory
        if payment_method in (PaymentMethod.CARD, PaymentMethod.CASH):
            self.payment_method = PaymentMethod(payment_method).value
        if transaction_date is not None and not self.is_bank_import:
            self.transaction_date = transaction_date
        self.validate()

    @property
    def is_deleted(self) -> bool:
        return self.deleted_at is not None

    @property
    def is_cash(self) -> bool:
        return self.payment_method == PaymentMethod.CASH

    @property
    def is_cash_withdrawal(self) -> bool:
        return self.payment_method == PaymentMethod.CASH_WITHDRAWAL

    def __repr__(self) -> str:
        sign = "+" if self.amount > 0 else ""
        return f"Transaction(id={self.id}, amount={sign}{self.amount} {self.currency}, {self.description[:30]})"
