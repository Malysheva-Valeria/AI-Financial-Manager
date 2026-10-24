"""Budget entity: a monthly 50/30/20 allocation of a user's income."""
from dataclasses import dataclass, field
from datetime import date, datetime
from decimal import Decimal
from typing import Optional

from app.domain.entities._common import to_decimal, utcnow
from app.domain.value_objects.money import MAX_AMOUNT
from app.domain.errors import DomainValidationError

ROUNDING_TOLERANCE = Decimal("1.00")  # allocations may differ from income by up to 1 UAH


@dataclass(eq=False)
class Budget:
    user_id: int
    monthly_income: Decimal
    needs_allocated: Decimal
    wants_allocated: Decimal
    savings_allocated: Decimal
    period_start_date: date
    period_end_date: date
    id: Optional[int] = None
    currency: str = "UAH"
    created_at: datetime = field(default_factory=utcnow)

    def __post_init__(self) -> None:
        self.validate()

    def validate(self) -> None:
        self.monthly_income = to_decimal(self.monthly_income)
        self.needs_allocated = to_decimal(self.needs_allocated)
        self.wants_allocated = to_decimal(self.wants_allocated)
        self.savings_allocated = to_decimal(self.savings_allocated)
        if self.monthly_income <= 0:
            raise DomainValidationError("Monthly income must be positive")
        if self.monthly_income > MAX_AMOUNT:
            raise DomainValidationError(f"Monthly income must not exceed {MAX_AMOUNT:,.2f}")
        if min(self.needs_allocated, self.wants_allocated, self.savings_allocated) < 0:
            raise DomainValidationError("Allocated amount cannot be negative")
        if self.period_end_date <= self.period_start_date:
            raise DomainValidationError("Period end must be after period start")
        if abs(self.total_allocated - self.monthly_income) > ROUNDING_TOLERANCE:
            raise DomainValidationError(
                f"Allocated amounts must sum to monthly income. "
                f"Expected: {self.monthly_income}, Got: {self.total_allocated}"
            )

    def reallocate(self, monthly_income, needs, wants, savings) -> None:
        """Change the income together with its 50/30/20 split; the new state must stay valid."""
        self.monthly_income, self.needs_allocated = monthly_income, needs
        self.wants_allocated, self.savings_allocated = wants, savings
        self.validate()

    @property
    def total_allocated(self) -> Decimal:
        return self.needs_allocated + self.wants_allocated + self.savings_allocated

    def covers(self, day: date) -> bool:
        return self.period_start_date <= day <= self.period_end_date

    def __repr__(self) -> str:
        return f"Budget(id={self.id}, income={self.monthly_income}, period={self.period_start_date:%Y-%m})"
