from decimal import Decimal

from app.domain.value_objects.money import round_money


def apply_50_30_20(income: Decimal) -> tuple[Decimal, Decimal, Decimal]:
    """
    Split income into (needs, wants, savings) using the 50/30/20 rule.
    Rounding remainder is added to needs to ensure the sum equals income exactly.
    """
    if income < 0:
        raise ValueError("income cannot be negative")

    # Quantize income to cents up front so needs (computed as a remainder
    # below) can't inherit sub-cent precision from an unusually precise input.
    income  = round_money(income)
    wants   = round_money(income * Decimal("0.30"))
    savings = round_money(income * Decimal("0.20"))
    needs   = income - wants - savings          # absorbs any rounding remainder
    return needs, wants, savings
