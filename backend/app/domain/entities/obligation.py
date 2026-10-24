"""Obligation entity: a fixed monthly payment (rent, utilities, loan...)."""
from dataclasses import dataclass, field
from datetime import datetime
from decimal import Decimal
from typing import Optional

from app.domain.entities._common import to_decimal, utcnow
from app.domain.value_objects.money import MAX_AMOUNT
from app.domain.errors import DomainValidationError

MAX_NAME_LENGTH = 100


@dataclass(eq=False)
class Obligation:
    user_id: int
    name: str
    amount: Decimal
    id: Optional[int] = None
    created_at: datetime = field(default_factory=utcnow)

    def __post_init__(self) -> None:
        self.validate()

    def validate(self) -> None:
        self.name = (self.name or "").strip()
        if not self.name or len(self.name) > MAX_NAME_LENGTH:
            raise DomainValidationError(f"Obligation name must be 1-{MAX_NAME_LENGTH} characters")
        self.amount = to_decimal(self.amount)
        if self.amount <= 0:
            raise DomainValidationError("Obligation amount must be positive")
        if self.amount > MAX_AMOUNT:
            raise DomainValidationError(f"Obligation amount must not exceed {MAX_AMOUNT:,.2f}")
