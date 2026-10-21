"""
Forecasting from real transaction history (manual entries + synced Monobank statements).
Pure functions — no I/O.
"""
import re
from collections import defaultdict
from datetime import date, timedelta
from decimal import Decimal
from typing import Optional

from app.application.use_cases.plan.cash import is_cash_expense, is_withdrawal
from app.infrastructure.persistence.transaction_model import (
    BudgetCategoryEnum,
    TransactionTypeEnum,
)

DAYS_PER_MONTH = Decimal("30.44")
HISTORY_MONTHS = 3
_NORMALIZE = re.compile(r"[^\w\s]|\d+", re.UNICODE)


def history_window(today: date) -> tuple[date, date]:
    """First day of the month HISTORY_MONTHS ago .. last day of the previous month."""
    first_this = today.replace(day=1)
    end = first_this - timedelta(days=1)
    y, m = first_this.year, first_this.month - HISTORY_MONTHS
    while m <= 0:
        m += 12
        y -= 1
    return date(y, m, 1), end


def _month_key(d: date) -> tuple[int, int]:
    return d.year, d.month


def normalize(description: str) -> str:
    return " ".join(_NORMALIZE.sub(" ", (description or "").lower()).split())


def analyze_history(transactions: list, today: date) -> Optional[dict]:
    """
    Aggregates the last full months. Returns None when there is no usable history.
    Savings-category expenses are transfers to savings, not consumption, so they
    do not reduce the surplus.
    """
    months: dict[tuple[int, int], dict[str, Decimal]] = defaultdict(
        lambda: {"income": Decimal("0"), "expense": Decimal("0"),
                 "cash_logged": Decimal("0"), "withdrawn": Decimal("0")}
    )
    for t in transactions:
        if t.transaction_date is None:
            continue
        bucket = months[_month_key(t.transaction_date)]
        amount = abs(t.amount)
        if is_withdrawal(t):
            bucket["withdrawn"] += amount      # cash wallet top-up, counted below
        elif t.transaction_type == TransactionTypeEnum.INCOME:
            bucket["income"] += amount
        elif t.category != BudgetCategoryEnum.SAVINGS:
            if is_cash_expense(t):
                bucket["cash_logged"] += amount
            else:
                bucket["expense"] += amount
    # Fully elapsed months: cash spent = whichever is larger, logged or withdrawn.
    for bucket in months.values():
        bucket["expense"] += max(bucket["cash_logged"], bucket["withdrawn"])

    if not months:
        return None

    n = len(months)
    avg_income = sum((m["income"] for m in months.values()), Decimal("0")) / n
    avg_expense = sum((m["expense"] for m in months.values()), Decimal("0")) / n
    return {
        "months_analyzed": n,
        "avg_monthly_income": float(avg_income.quantize(Decimal("0.01"))),
        "avg_monthly_expense": float(avg_expense.quantize(Decimal("0.01"))),
        "avg_monthly_surplus": float((avg_income - avg_expense).quantize(Decimal("0.01"))),
    }


def detect_recurring(transactions: list, known_names: list[str]) -> list[dict]:
    """
    Expenses that repeat in 2+ different months with a similar amount (±15%) look like
    fixed obligations (rent, subscriptions, loan payments). Skips ones already tracked.
    """
    groups: dict[str, list] = defaultdict(list)
    for t in transactions:
        if t.transaction_type != TransactionTypeEnum.EXPENSE or t.transaction_date is None:
            continue
        if is_withdrawal(t):
            continue
        key = normalize(t.description)
        if key:
            groups[key].append(t)

    known = [k.lower() for k in known_names]
    found = []
    for key, items in groups.items():
        if any(k and (k in key or key in k) for k in known):
            continue
        by_month: dict[tuple[int, int], Decimal] = {}
        for t in items:
            by_month[_month_key(t.transaction_date)] = abs(t.amount)
        if len(by_month) < 2:
            continue
        amounts = sorted(by_month.values())
        median = amounts[len(amounts) // 2]
        if all(abs(a - median) <= median * Decimal("0.15") for a in amounts):
            found.append({"name": key, "amount": float(median), "months_seen": len(by_month)})
    return sorted(found, key=lambda x: x["amount"], reverse=True)[:5]


def forecast_goals(goal_rows: list[dict], history: Optional[dict], today: date) -> None:
    """
    Adds `forecast` to each goal row (in place):
      planned_date    — when the goal is reached if the planned monthly contribution is kept
      realistic_date  — when it is reached at the user's *actual* historical saving pace
                        (average monthly surplus, shared between goals pro rata)
      on_pace         — realistic date is not later than the deadline (None without deadline/history)
    """
    surplus = Decimal(str(history["avg_monthly_surplus"])) if history else None
    total_plan = sum((Decimal(str(g["monthly_contribution"])) for g in goal_rows), Decimal("0"))
    active = [g for g in goal_rows if g["remaining"] > 0]

    for g in goal_rows:
        remaining = Decimal(str(g["remaining"]))
        planned = g["achievable_by"] if remaining > 0 else None

        realistic: Optional[str] = None
        months_needed: Optional[float] = None
        if remaining <= 0:
            realistic = today.isoformat()
            months_needed = 0.0
        elif surplus is not None and surplus > 0:
            if total_plan > 0:
                share = Decimal(str(g["monthly_contribution"])) / total_plan
            else:
                share = Decimal("1") / len(active)
            monthly = surplus * share
            if monthly > 0:
                months = remaining / monthly
                months_needed = float(round(months, 1))
                realistic = (today + timedelta(days=int(months * DAYS_PER_MONTH) + 1)).isoformat()

        on_pace = None
        if g["deadline"] and realistic is not None:
            on_pace = realistic <= g["deadline"]
        elif g["deadline"] and history is not None and remaining > 0:
            on_pace = False  # no positive surplus -> the deadline is not reachable at this pace

        g["forecast"] = {
            "planned_date": planned,
            "realistic_date": realistic,
            "months_needed": months_needed,
            "on_pace": on_pace,
        }
