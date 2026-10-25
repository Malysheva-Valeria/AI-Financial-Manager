"""Input validators shared by the request schemas. Each returns the cleaned value or raises ValueError,
which is what pydantic expects from a field validator."""
import re
from datetime import date
from decimal import Decimal
from typing import Optional
from app.shared.helpers import today

_CURRENCY = re.compile(r"^[A-Z]{3}$")


def currency_code(value: str) -> str:
    """ISO 4217 code, normalised to upper case."""
    code = (value or "").strip().upper()
    if not _CURRENCY.match(code):
        raise ValueError("currency must be a 3-letter ISO 4217 code")
    return code


def not_in_future(value: Optional[date], field: str = "date") -> Optional[date]:
    if value is not None and value > today():
        raise ValueError(f"{field} cannot be in the future")
    return value


def within_limit(amount: float | Decimal, limit: Decimal, field: str = "Amount") -> float | Decimal:
    """The size of `amount` must not exceed `limit` (what the database column can hold)."""
    if abs(amount) > limit:
        raise ValueError(f"{field} must not exceed {limit:,.2f}")
    return amount
