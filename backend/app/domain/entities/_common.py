"""Small helpers shared by the entities (not part of the public domain API)."""
from datetime import datetime, timezone
from decimal import Decimal


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


def to_decimal(value) -> Decimal:
    """Money fields arrive as Decimal, int, float or str; compare them as Decimal."""
    return value if isinstance(value, Decimal) else Decimal(str(value))
