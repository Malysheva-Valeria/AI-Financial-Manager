from typing import Optional, List
from pydantic import BaseModel, Field, field_validator, ConfigDict
from datetime import date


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

    @field_validator("amount")
    @classmethod
    def amount_not_zero(cls, v: float) -> float:
        if v == 0:
            raise ValueError("Amount cannot be zero")
        return v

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
        if v and v > date.today():
            raise ValueError("transaction_date cannot be in the future")
        return v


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

    model_config = ConfigDict(from_attributes=True)


class PaginatedTransactionResponse(BaseModel):
    items: List[TransactionResponse]
    total: int
    page: int
    per_page: int
    total_pages: int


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
