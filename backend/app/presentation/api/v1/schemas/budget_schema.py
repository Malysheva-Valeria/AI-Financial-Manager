from decimal import Decimal
from datetime import date

from pydantic import BaseModel, Field, field_validator, model_validator, ConfigDict

from app.domain.entities import Budget
from app.domain.value_objects.money import MAX_AMOUNT
from app.shared.validators import currency_code


class BudgetCreate(BaseModel):
    """iOS CreateBudgetRequest."""
    monthly_income: Decimal = Field(..., gt=0, le=MAX_AMOUNT, decimal_places=2, description="Monthly income (positive)")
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
        return currency_code(v)


class BudgetUpdate(BaseModel):
    """iOS UpdateBudgetRequest — only income can change (50/30/20 auto-recalculates)."""
    monthly_income: Decimal = Field(..., gt=0, le=MAX_AMOUNT, decimal_places=2)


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

    @classmethod
    def from_entity(cls, b: Budget) -> "BudgetResponse":
        return cls(
            id=str(b.id),
            user_id=str(b.user_id),
            monthly_income=float(b.monthly_income),
            currency=b.currency,
            allocated_needs=float(b.needs_allocated),
            allocated_wants=float(b.wants_allocated),
            allocated_savings=float(b.savings_allocated),
            period_start_date=b.period_start_date.isoformat(),
            period_end_date=b.period_end_date.isoformat(),
            created_at=b.created_at.isoformat(),
            updated_at=b.created_at.isoformat(),
        )


class SafeToSpendResponse(BaseModel):
    """Aligned with iOS SafeToSpendResponse."""
    safe_to_spend_daily: float
    currency: str
    days_left: int
    remaining_month: float   # what is left of the everyday pool this month
    remaining_wants: float   # deprecated alias of remaining_month
