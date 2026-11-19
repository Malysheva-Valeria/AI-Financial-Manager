"""Data transfer objects for budgets (presentation -> application)."""
from dataclasses import dataclass
from datetime import date
from decimal import Decimal
from typing import Optional


@dataclass(frozen=True)
class CreateBudgetDTO:
    monthly_income: Decimal
    currency: str
    period_start_date: date
    period_end_date: date


@dataclass(frozen=True)
class UpdateBudgetDTO:
    """Any part may be omitted. The three category limits are given together or not at all."""
    monthly_income: Optional[Decimal] = None
    needs: Optional[Decimal] = None
    wants: Optional[Decimal] = None
    savings: Optional[Decimal] = None
