"""Data transfer objects for transactions (presentation -> application)."""
from dataclasses import dataclass
from datetime import date
from decimal import Decimal
from typing import Optional


@dataclass(frozen=True)
class CreateTransactionDTO:
    amount: Decimal | float
    description: Optional[str] = None
    transaction_type: str = "EXPENSE"   # INCOME / EXPENSE
    category: Optional[str] = None      # NEEDS / WANTS / SAVINGS; the AI picks one when omitted
    currency: str = "UAH"
    source: str = "MANUAL"              # MANUAL / MONOBANK (legacy: CASH_MANUAL, CARD_AUTO)
    payment_method: Optional[str] = None  # CARD / CASH / CASH_WITHDRAWAL
    transaction_date: Optional[date] = None
    mono_transaction_id: Optional[str] = None
    idempotency_key: Optional[str] = None  # a retry with the same key returns the first result
    is_ai_categorized: bool = False
    subcategory: Optional[str] = None


@dataclass(frozen=True)
class UpdateTransactionDTO:
    """Every field is optional: None leaves the stored value unchanged."""
    amount: Decimal | float | None = None
    description: Optional[str] = None
    category: Optional[str] = None
    payment_method: Optional[str] = None
    transaction_date: Optional[date] = None
    subcategory: Optional[str] = None
