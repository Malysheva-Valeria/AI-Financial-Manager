"""
SQLModel Transaction - ORM model for database.
Separate from domain entity (Dependency Inversion Principle).
"""
from decimal import Decimal
from datetime import datetime, timezone, date
from typing import Optional, TYPE_CHECKING
from sqlmodel import SQLModel, Field, Column, Relationship
from sqlalchemy import Numeric, String, Enum as SQLEnum, DateTime, Date, ForeignKey, CheckConstraint, UniqueConstraint
from pydantic import field_validator

from app.domain.value_objects.budget_category import BudgetCategory
from app.domain.value_objects.transaction_source import TransactionSource
from app.domain.value_objects.transaction_type import TransactionType

if TYPE_CHECKING:
    from app.infrastructure.persistence.user_model import UserModel


class TransactionModel(SQLModel, table=True):
    """
    Transaction database model with Pydantic validation.
    
    Represents financial transactions (income/expense) for users.
    Supports manual entry and Monobank API sync.
    """
    __tablename__ = "transactions"
    
    # Add constraint at table level
    __table_args__ = (
        CheckConstraint('amount != 0', name='check_amount_not_zero'),
        UniqueConstraint('user_id', 'idempotency_key', name='uq_transaction_idempotency'),
    )

    # Primary Key
    id: Optional[int] = Field(default=None, primary_key=True)

    # Foreign Key to User
    user_id: int = Field(
        sa_column=Column(
            ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
            index=True
        ),
        description="User who owns this transaction"
    )

    # Transaction Details
    amount: Decimal = Field(
        sa_column=Column(Numeric(precision=10, scale=2), nullable=False),
        description="Amount (positive for income, negative for expense)"
    )
    
    currency: str = Field(
        default="UAH",
        sa_column=Column(String(3), nullable=False),
        min_length=3,
        max_length=3,
        description="Currency code (ISO 4217)"
    )
    
    description: str = Field(
        sa_column=Column(String(255), nullable=False),
        min_length=1,
        max_length=255,
        description="Transaction description"
    )

    # Categorization
    category: BudgetCategory = Field(
        sa_column=Column(SQLEnum(BudgetCategory, name="budgetcategoryenum"), nullable=False),
        description="Budget category (NEEDS/WANTS/SAVINGS)"
    )
    
    transaction_type: TransactionType = Field(
        sa_column=Column(SQLEnum(TransactionType, name="transactiontypeenum"), nullable=False),
        description="Income or Expense"
    )
    
    source: TransactionSource = Field(
        default=TransactionSource.MANUAL,
        sa_column=Column(
            SQLEnum(TransactionSource, name="transactionsourceenum"),
            nullable=False,
            server_default=TransactionSource.MANUAL.value
        ),
        description="Manual or Monobank"
    )
    
    is_ai_categorized: bool = Field(
        default=False,
        description="Whether category was predicted by AI"
    )

    # How the money moved: CARD (default), CASH (paid/received in cash),
    # CASH_WITHDRAWAL (ATM cash-out: money moves to the cash wallet, not spending)
    payment_method: str = Field(
        default="CARD",
        sa_column=Column(String(20), nullable=False, server_default="CARD"),
        max_length=20,
        description="CARD / CASH / CASH_WITHDRAWAL"
    )

    # User-specified date (when the transaction actually occurred)
    transaction_date: Optional[date] = Field(
        default=None,
        sa_column=Column(Date, nullable=True),
        description="Date when transaction occurred (user-specified, defaults to today)"
    )

    # Monobank Integration
    mono_transaction_id: Optional[str] = Field(
        default=None,
        sa_column=Column(String(100), unique=True, nullable=True),
        max_length=100,
        description="Monobank transaction ID for deduplication"
    )

    # Client-chosen key that makes a retried POST return the stored transaction instead of a duplicate
    idempotency_key: Optional[str] = Field(
        default=None,
        sa_column=Column(String(64), nullable=True),
        max_length=64,
    )

    # Free label under the NEEDS/WANTS/SAVINGS bucket ("groceries", "transport")
    subcategory: Optional[str] = Field(
        default=None,
        sa_column=Column(String(40), nullable=True),
        max_length=40,
    )

    # Timestamps (timezone-aware)
    created_at: datetime = Field(
        default_factory=lambda: datetime.now(timezone.utc),
        sa_column=Column(DateTime(timezone=True), nullable=False, index=True),
        description="Transaction date"
    )

    # Soft Delete
    deleted_at: Optional[datetime] = Field(
        default=None,
        sa_column=Column(DateTime(timezone=True), nullable=True),
        description="Soft delete timestamp"
    )

    # Relationship
    user: Optional["UserModel"] = Relationship(back_populates="transactions")

    # Pydantic Validators
    @field_validator('amount')
    @classmethod
    def validate_amount(cls, v: Decimal) -> Decimal:
        """Validate amount is not zero."""
        if v == 0:
            raise ValueError("Amount cannot be zero")
        return v

    @field_validator('description')
    @classmethod
    def validate_description(cls, v: str) -> str:
        """Validate description is not empty."""
        if not v or v.strip() == "":
            raise ValueError("Description cannot be empty")
        return v.strip()

    @field_validator('currency')
    @classmethod
    def validate_currency(cls, v: str) -> str:
        """Normalize currency to uppercase."""
        if not v:
            raise ValueError("Currency cannot be empty")
        return v.upper().strip()

    @field_validator('created_at', mode='before')
    @classmethod
    def validate_not_future(cls, v: datetime) -> datetime:
        """Validate transaction date is not in the future."""
        if isinstance(v, datetime) and v > datetime.now(timezone.utc):
            raise ValueError("Transaction date cannot be in the future")
        return v

    class Config:
        """Pydantic config."""
        json_schema_extra = {
            "example": {
                "user_id": 1,
                "amount": "-150.50",
                "currency": "UAH",
                "description": "Groceries at ATB",
                "category": "NEEDS",
                "transaction_type": "EXPENSE",
                "source": "MANUAL",
                "is_ai_categorized": False
            }
        }

    def __repr__(self) -> str:
        """String representation."""
        sign = "+" if self.amount > 0 else ""
        return f"TransactionModel(id={self.id}, amount={sign}{self.amount} {self.currency}, {self.description[:30]})"
