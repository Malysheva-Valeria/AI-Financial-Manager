"""Parse money amounts from chat text ("10 000", "1,200", "35к", "40 тис")."""
import re
from decimal import Decimal, InvalidOperation
from typing import Optional

NUMBER = (
    r"(?<![\d.,])(?:\d{1,3}(?:[   .,]\d{3})+|\d+)(?:[.,]\d{1,2})?(?![\d])"
    r"(?:\s*(?:к|k|тис\w*|тыс\w*)(?![a-zа-яіїєґ]))?"
)
_NUMBER = re.compile(NUMBER, re.IGNORECASE)
_ISO_DATE = re.compile(r"\d{4}-\d{2}-\d{2}")
_THOUSANDS_SUFFIX = re.compile(r"\s*(?:к|k|тис\w*|тыс\w*)$", re.IGNORECASE)


def to_amount(raw: str) -> Optional[Decimal]:
    """One number as written (see the module docstring) -> Decimal, or None."""
    text = raw.strip()
    multiplier = Decimal("1")
    suffix = _THOUSANDS_SUFFIX.search(text)
    if suffix:
        multiplier = Decimal("1000")
        text = text[: suffix.start()]
    text = re.sub(r"[   ]", "", text)
    # kopecks: a separator followed by one or two digits at the end
    m = re.fullmatch(r"(.*?)[.,](\d{1,2})", text)
    whole, cents = (m.group(1), m.group(2)) if m else (text, "")
    whole = re.sub(r"[.,]", "", whole)
    try:
        value = Decimal(f"{whole}.{cents}" if cents else whole) * multiplier
    except InvalidOperation:
        return None
    return value if value.is_finite() else None


def amount_spans(text: str) -> list[tuple[Decimal, int]]:
    """Every amount in the text with the position where it starts."""
    text = _ISO_DATE.sub(lambda m: " " * len(m.group(0)), text or "")
    found = []
    for m in _NUMBER.finditer(text):
        value = to_amount(m.group(0))
        if value is not None:
            found.append((value, m.start()))
    return found


def amounts_in(text: str) -> list[Decimal]:
    """Every amount in the text, in order of appearance."""
    text = _ISO_DATE.sub(" ", text or "")
    found = []
    for m in _NUMBER.finditer(text):
        value = to_amount(m.group(0))
        if value is not None:
            found.append(value)
    return found


def same_amount(value, candidates: list[Decimal]) -> bool:
    """True if `value` (from the model: int, float or str) is one of the amounts the user wrote."""
    try:
        wanted = Decimal(str(value)).quantize(Decimal("0.01"))
    except (InvalidOperation, ValueError):
        return False
    return any(c.quantize(Decimal("0.01")) == wanted for c in candidates)
