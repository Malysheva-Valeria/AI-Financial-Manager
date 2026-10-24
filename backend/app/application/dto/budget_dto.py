"""Data transfer objects for budgets (presentation -> application)."""
from dataclasses import dataclass
from datetime import date
from decimal import Decimal


@dataclass(frozen=True)
class CreateBudgetDTO:
    monthly_income: Decimal
    currency: str
    period_start_date: date
    period_end_date: date


@dataclass(frozen=True)
class UpdateBudgetDTO:
    monthly_income: Decimal
