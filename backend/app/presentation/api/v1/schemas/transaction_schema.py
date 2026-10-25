from typing import Optional, List
from pydantic import BaseModel, Field, field_validator, ConfigDict
from datetime import date

from app.application.dto.page import Page
from app.domain.entities import Transaction
from app.domain.value_objects.money import MAX_AMOUNT
from app.shared.validators import currency_code, not_in_future, within_limit

from app.presentation.api.v1.schemas.common import PaginatedResponse


class TransactionCreate(BaseModel):
    """
    Request body for creating a transaction.
    Aligned with iOS CreateTransactionRequest DTO.
    """
    type: str = Field(..., description="INCOME or EXPENSE")
    amount: float = Field(..., description="Transaction amount (positive value)")
    currency: str = Field(default="UAH", max_length=3)
    source: str = Field(default="MANUAL", description="MANUAL, MONOBANK, CASH_MANUAL, CARD_AUTO")
    category: Optional[str] = Field(None, description="NEEDS, WANTS, SAVINGS. AI categorizes if omitted.")
    description: Optional[str] = Field(None, max_length=255)
    transaction_date: Optional[date] = Field(None, description="Date of transaction (defaults to today)")
    payment_method: Optional[str] = Field(None, description="CARD or CASH (default CARD; CASH_MANUAL source implies CASH)")
    subcategory: Optional[str] = Field(None, max_length=40, description="Free label under the category, e.g. groceries")

    @field_validator("amount")
    @classmethod
    def amount_not_zero(cls, v: float) -> float:
        if v == 0:
            raise ValueError("Amount cannot be zero")
        return within_limit(v, MAX_AMOUNT)  # NUMERIC(10, 2): anything larger used to overflow in Postgres as a 500

    @field_validator("payment_method")
    @classmethod
    def validate_payment_method(cls, v: Optional[str]) -> Optional[str]:
        if v is None:
            return v
        v = v.upper()
        if v not in ("CARD", "CASH"):
            raise ValueError("payment_method must be CARD or CASH")
        return v

    @field_validator("type")
    @classmethod
    def validate_type(cls, v: str) -> str:
        v = v.upper()
        if v not in ("INCOME", "EXPENSE"):
            raise ValueError("type must be INCOME or EXPENSE")
        return v

    @field_validator("transaction_date")
    @classmethod
    def date_not_future(cls, v: Optional[date]) -> Optional[date]:
        return not_in_future(v, "transaction_date")

    @field_validator("currency")
    @classmethod
    def normalise_currency(cls, v: str) -> str:
        return currency_code(v)


class TransactionResponse(BaseModel):
    """
    Response body for a single transaction.
    Aligned with iOS TransactionDTO.
    """
    id: str
    user_id: str
    type: str
    amount: float
    currency: str
    source: str
    category: str
    description: Optional[str] = None
    transaction_date: Optional[str] = None
    monobank_transaction_id: Optional[str] = None
    is_deleted: bool = False
    created_at: str
    updated_at: str
    is_ai_categorized: bool = False
    payment_method: str = "CARD"
    subcategory: Optional[str] = None

    model_config = ConfigDict(from_attributes=True)

    @classmethod
    def from_entity(cls, t: Transaction) -> "TransactionResponse":
        return cls(
            id=str(t.id),
            user_id=str(t.user_id),
            type=t.transaction_type.value,
            amount=float(t.amount),
            currency=t.currency,
            source=t.source.value,
            category=t.category.value,
            description=t.description or None,
            transaction_date=t.transaction_date.isoformat() if t.transaction_date else None,
            monobank_transaction_id=t.mono_transaction_id,
            is_deleted=t.is_deleted,
            created_at=t.created_at.isoformat(),
            updated_at=t.created_at.isoformat(),   # transactions have no separate update time
            is_ai_categorized=t.is_ai_categorized,
            payment_method=t.payment_method,
            subcategory=t.subcategory,
        )


class PaginatedTransactionResponse(PaginatedResponse[TransactionResponse]):
    @classmethod
    def from_page(cls, page: Page[Transaction]) -> "PaginatedTransactionResponse":
        return cls(
            items=[TransactionResponse.from_entity(t) for t in page.items],
            total=page.total, page=page.page, per_page=page.per_page, total_pages=page.total_pages,
        )


class DailyExpense(BaseModel):
    date: str
    amount: float


class TransactionSummaryResponse(BaseModel):
    """GET /transactions/summary — totals and breakdowns for a date range."""
    start_date: str
    end_date: str
    total_income: float
    total_expense: float
    net: float
    expense_by_category: dict[str, float]
    daily_expenses: List[DailyExpense]
