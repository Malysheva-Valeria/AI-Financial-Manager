"""Money value object: an exact amount of one currency, rounded to the cent."""
from dataclasses import dataclass
from decimal import ROUND_HALF_UP, Decimal, InvalidOperation
from app.domain.errors import DomainValidationError

CENT = Decimal("0.01")

# Largest values the database columns hold: NUMERIC(10, 2) and NUMERIC(12, 2).
MAX_AMOUNT = Decimal("99999999.99")        # transactions, budgets, obligations
MAX_GOAL_AMOUNT = Decimal("9999999999.99")  # savings goals


def round_money(value) -> Decimal:
    """Round any numeric (Decimal, int, float, str) to cents, half up."""
    amount = value if isinstance(value, Decimal) else Decimal(str(value))
    return amount.quantize(CENT, rounding=ROUND_HALF_UP)


@dataclass(frozen=True)
class Money:
    amount: Decimal
    currency: str = "UAH"

    def __post_init__(self) -> None:
        object.__setattr__(self, "amount", round_money(self.amount))
        object.__setattr__(self, "currency", self.currency.strip().upper())

    @classmethod
    def positive(cls, raw, currency: str = "UAH", maximum: Decimal = MAX_AMOUNT) -> "Money":
        """Parse user input that must be a positive amount that fits the database (obligation, contribution...)."""
        try:
            money = cls(raw, currency)
        except (InvalidOperation, ValueError, TypeError):
            raise DomainValidationError("invalid amount")
        if money.amount <= 0:
            raise DomainValidationError("amount must be positive")
        if money.amount > maximum:
            raise DomainValidationError(f"amount must not exceed {maximum:,.2f}")
        return money

    def _same_currency(self, other: "Money") -> None:
        if self.currency != other.currency:
            raise DomainValidationError(f"currency mismatch: {self.currency} vs {other.currency}")

    def __add__(self, other: "Money") -> "Money":
        self._same_currency(other)
        return Money(self.amount + other.amount, self.currency)

    def __sub__(self, other: "Money") -> "Money":
        self._same_currency(other)
        return Money(self.amount - other.amount, self.currency)

    def __str__(self) -> str:
        return f"{self.amount} {self.currency}"
