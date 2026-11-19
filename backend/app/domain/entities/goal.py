"""Goal entity: a savings goal with a target amount and an optional deadline."""
from dataclasses import dataclass, field
from datetime import date, datetime
from decimal import Decimal
from typing import Optional

from app.domain.entities._common import to_decimal, utcnow
from app.domain.value_objects.money import MAX_GOAL_AMOUNT
from app.domain.errors import DomainValidationError

MAX_NAME_LENGTH = 100


@dataclass(eq=False)
class Goal:
    user_id: int
    name: str
    target_amount: Decimal
    id: Optional[int] = None
    saved_amount: Decimal = Decimal("0")
    deadline: Optional[date] = None
    # Set aside during the budget period that starts on contribution_period_start: the plan keeps it out of
    # the spendable pool (a contribution must never give money back to the daily allowance).
    contributed_this_period: Decimal = Decimal("0")
    contribution_period_start: Optional[date] = None
    created_at: datetime = field(default_factory=utcnow)

    def __post_init__(self) -> None:
        self.validate()

    def validate(self) -> None:
        self.name = (self.name or "").strip()
        if not self.name or len(self.name) > MAX_NAME_LENGTH:
            raise DomainValidationError(f"Goal name must be 1-{MAX_NAME_LENGTH} characters")
        self.target_amount = to_decimal(self.target_amount)
        self.saved_amount = to_decimal(self.saved_amount)
        self.contributed_this_period = to_decimal(self.contributed_this_period or 0)
        if self.target_amount <= 0:
            raise DomainValidationError("Goal target must be positive")
        if self.saved_amount < 0:
            raise DomainValidationError("Saved amount cannot be negative")
        if max(self.target_amount, self.saved_amount) > MAX_GOAL_AMOUNT:
            raise DomainValidationError(f"Goal amounts must not exceed {MAX_GOAL_AMOUNT:,.2f}")

    def contribute(self, amount, period_start: Optional[date] = None) -> None:
        """Add a contribution for the budget period starting at period_start."""
        amount = to_decimal(amount)
        if amount <= 0:
            raise DomainValidationError("Contribution must be positive")
        previous = (self.saved_amount, self.contributed_this_period, self.contribution_period_start)
        self.saved_amount = self.saved_amount + amount
        if period_start is not None:
            if self.contribution_period_start != period_start:
                self.contributed_this_period, self.contribution_period_start = Decimal("0"), period_start
            self.contributed_this_period += amount
        try:
            self.validate()
        except DomainValidationError:
            self.saved_amount, self.contributed_this_period, self.contribution_period_start = previous
            raise

    def contributed_in(self, period_start: date) -> Decimal:
        """Amount contributed in the given budget period."""
        return self.contributed_this_period if self.contribution_period_start == period_start else Decimal("0")

    @property
    def remaining(self) -> Decimal:
        return max(self.target_amount - self.saved_amount, Decimal("0"))

    @property
    def is_reached(self) -> bool:
        return self.saved_amount >= self.target_amount
