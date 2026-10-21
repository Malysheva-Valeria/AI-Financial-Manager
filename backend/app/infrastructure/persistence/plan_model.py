"""
SQLModel models for the personalised budget plan:
  - ObligationModel: fixed monthly payments (rent, utilities, loans...)
  - GoalModel: savings goals with a target amount and an optional deadline
"""
from decimal import Decimal
from datetime import datetime, timezone, date
from typing import Optional
from sqlmodel import SQLModel, Field, Column
from sqlalchemy import Numeric, String, Date, DateTime, ForeignKey


class ObligationModel(SQLModel, table=True):
    __tablename__ = "obligations"

    id: Optional[int] = Field(default=None, primary_key=True)
    user_id: int = Field(
        sa_column=Column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    )
    name: str = Field(sa_column=Column(String(100), nullable=False), min_length=1, max_length=100)
    amount: Decimal = Field(sa_column=Column(Numeric(precision=10, scale=2), nullable=False))
    created_at: datetime = Field(
        default_factory=lambda: datetime.now(timezone.utc),
        sa_column=Column(DateTime(timezone=True), nullable=False),
    )


class GoalModel(SQLModel, table=True):
    __tablename__ = "goals"

    id: Optional[int] = Field(default=None, primary_key=True)
    user_id: int = Field(
        sa_column=Column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    )
    name: str = Field(sa_column=Column(String(100), nullable=False), min_length=1, max_length=100)
    target_amount: Decimal = Field(sa_column=Column(Numeric(precision=12, scale=2), nullable=False))
    saved_amount: Decimal = Field(
        default=Decimal("0"),
        sa_column=Column(Numeric(precision=12, scale=2), nullable=False, server_default="0"),
    )
    deadline: Optional[date] = Field(default=None, sa_column=Column(Date, nullable=True))
    created_at: datetime = Field(
        default_factory=lambda: datetime.now(timezone.utc),
        sa_column=Column(DateTime(timezone=True), nullable=False),
    )
