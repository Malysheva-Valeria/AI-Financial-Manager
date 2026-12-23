"""Irregular income (pocket money, gigs): the plan works with money actually received, and the daily
allowance stretches it until the next payment the user's own history predicts."""
from datetime import date, timedelta
from decimal import Decimal
from statistics import median
from typing import Optional

from app.domain.value_objects.money import round_money
from app.domain.value_objects.transaction_type import TransactionType

MONTHLY, IRREGULAR = "MONTHLY", "IRREGULAR"
INCOME_MODES = (MONTHLY, IRREGULAR)
RHYTHM_LOOKBACK_DAYS = 90
MIN_PAYMENTS_FOR_RHYTHM = 3   # two gaps between payments before predicting the next one


def _incomes(transactions: list) -> list:
    return [t for t in transactions if t.transaction_type == TransactionType.INCOME and t.transaction_date]


def received(transactions: list) -> Decimal:
    return sum((abs(t.amount) for t in _incomes(transactions)), Decimal("0"))


def carried_over(previous_period: list) -> Decimal:
    """Left from last period: what came in minus everything that went out (savings included), never negative."""
    spent = sum((abs(t.amount) for t in previous_period if t.transaction_type == TransactionType.EXPENSE),
                Decimal("0"))
    return max(received(previous_period) - spent, Decimal("0"))


def income_rhythm(transactions: list, today: date) -> Optional[dict]:
    """How often and how much money usually comes, from the last RHYTHM_LOOKBACK_DAYS; None while unknown."""
    days = sorted({t.transaction_date for t in _incomes(transactions)
                   if today - timedelta(days=RHYTHM_LOOKBACK_DAYS) <= t.transaction_date <= today})
    if len(days) < MIN_PAYMENTS_FOR_RHYTHM:
        return None
    by_day: dict[date, Decimal] = {}
    for t in _incomes(transactions):
        if t.transaction_date in days:
            by_day[t.transaction_date] = by_day.get(t.transaction_date, Decimal("0")) + abs(t.amount)
    interval = max(round(median((b - a).days for a, b in zip(days, days[1:]))), 1)
    next_expected = days[-1] + timedelta(days=interval)
    return {
        "interval_days": interval,
        "typical_amount": float(round_money(Decimal(median(by_day.values())))),
        "last_received": days[-1].isoformat(),
        "next_expected": next_expected.isoformat(),
        "overdue": next_expected <= today,
    }


def stretch_allowance(plan: dict, rhythm: Optional[dict], today: date) -> None:
    """Spread what is left over the days until the next expected payment instead of the whole period.
    Without a rhythm, or when the payment is late, the money has to last until the period ends."""
    days = plan["days_left"]
    if rhythm and not rhythm["overdue"]:
        days = max(min((date.fromisoformat(rhythm["next_expected"]) - today).days, days), 1)
    plan["allowance_days"] = days
    plan["daily_allowance"] = float(round_money(max(Decimal(str(plan["remaining_pool"])), Decimal("0")) / days))
