from decimal import Decimal
from datetime import date
from typing import Optional

from pydantic import BaseModel, Field, field_validator, model_validator, ConfigDict


class BudgetCreate(BaseModel):
    """iOS CreateBudgetRequest."""
    monthly_income: Decimal = Field(..., gt=0, description="Monthly income (positive)")
    currency: str = Field(default="UAH", min_length=3, max_length=3)
    period_start_date: date = Field(..., description="First day of the budget month")
    period_end_date: date = Field(..., description="Last day of the budget month")

    @model_validator(mode="after")
    def period_order(self):
        if self.period_end_date <= self.period_start_date:
            raise ValueError("period_end_date must be after period_start_date")
        return self

    @field_validator("currency")
    @classmethod
    def upper_currency(cls, v: str) -> str:
        return v.upper()


class BudgetUpdate(BaseModel):
    """iOS UpdateBudgetRequest — only income can change (50/30/20 auto-recalculates)."""
    monthly_income: Decimal = Field(..., gt=0)


class BudgetResponse(BaseModel):
    """Aligned with iOS BudgetDTO."""
    id: str
    user_id: str
    monthly_income: float
    currency: str
    allocated_needs: float
    allocated_wants: float
    allocated_savings: float
    period_start_date: str
    period_end_date: str
    created_at: str
    updated_at: str

    model_config = ConfigDict(from_attributes=True)


class SafeToSpendResponse(BaseModel):
    """Aligned with iOS SafeToSpendResponse."""
    safe_to_spend_daily: float
    currency: str
    days_left: int
    remaining_wants: float
