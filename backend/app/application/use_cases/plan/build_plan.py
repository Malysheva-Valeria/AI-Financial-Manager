"""
Personalised budget plan — pure, deterministic maths (no I/O, no AI).

    income
      - fixed obligations (rent, utilities, loans...)
      - goal contributions (what must be set aside monthly to reach each goal)
      = pool for day-to-day spending  ->  divided by days left = daily allowance

The AI never does this arithmetic; it only edits the inputs (obligations/goals)
from conversation and narrates the result.
"""
from datetime import date, timedelta
from decimal import Decimal, ROUND_HALF_UP
from typing import Optional

CENT = Decimal("0.01")
DAYS_PER_MONTH = Decimal("30.44")
# Never let goals eat the whole free income: this share of (income - obligations)
# is always kept for everyday life (food, transport...).
LIVING_RESERVE_SHARE = Decimal("0.30")
# Goals without a deadline get this share of (income - obligations), split evenly.
OPEN_GOAL_SHARE = Decimal("0.20")


def _q(v: Decimal) -> Decimal:
    return v.quantize(CENT, rounding=ROUND_HALF_UP)


def _months_between(today: date, deadline: date) -> Decimal:
    return max(Decimal((deadline - today).days) / DAYS_PER_MONTH, Decimal("1"))


def build_plan(
    *,
    income: Decimal,
    currency: str,
    obligations: list[tuple[int, str, Decimal]],
    goals: list[dict],
    flexible_spent: Decimal,
    today: date,
    period_start: date,
    period_end: date,
) -> dict:
    """
    obligations: [(id, name, amount)]
    goals: [{id, name, target, saved, deadline|None}]
    flexible_spent: everyday spending in the period (excluding obligation payments & savings)
    """
    days_left = max((period_end - today).days + 1, 1)
    obligations_total = sum((a for _, _, a in obligations), Decimal("0"))
    available = max(income - obligations_total, Decimal("0"))

    # 1) What each goal asks for
    open_goals = [g for g in goals if g["deadline"] is None and g["target"] > g["saved"]]
    open_share = (available * OPEN_GOAL_SHARE / len(open_goals)) if open_goals else Decimal("0")
    requested: dict[int, Decimal] = {}
    for g in goals:
        remaining = max(g["target"] - g["saved"], Decimal("0"))
        if remaining == 0:
            requested[g["id"]] = Decimal("0")
        elif g["deadline"] is None:
            requested[g["id"]] = min(open_share, remaining)
        else:
            requested[g["id"]] = remaining / _months_between(today, g["deadline"])

    # 2) Fit into what is affordable
    cap = available * (Decimal("1") - LIVING_RESERVE_SHARE)
    total_requested = sum(requested.values(), Decimal("0"))
    scale = Decimal("1") if total_requested <= cap or total_requested == 0 else cap / total_requested

    goal_rows = []
    contributions_total = Decimal("0")
    for g in goals:
        remaining = max(g["target"] - g["saved"], Decimal("0"))
        monthly = _q(requested[g["id"]] * scale)
        contributions_total += monthly
        feasible = scale == 1
        achievable_by: Optional[date] = None
        if remaining > 0 and monthly > 0:
            months_needed = remaining / monthly
            achievable_by = today + timedelta(days=int(months_needed * DAYS_PER_MONTH) + 1)
        goal_rows.append({
            "id": g["id"],
            "name": g["name"],
            "target_amount": float(g["target"]),
            "saved_amount": float(g["saved"]),
            "remaining": float(remaining),
            "deadline": g["deadline"].isoformat() if g["deadline"] else None,
            "monthly_contribution": float(monthly),
            "requested_monthly": float(_q(requested[g["id"]])),
            "feasible": feasible,
            "achievable_by": achievable_by.isoformat() if achievable_by else None,
            "progress": float(min(g["saved"] / g["target"], Decimal("1"))) if g["target"] > 0 else 0.0,
        })

    # 3) Everyday pool
    pool = income - obligations_total - contributions_total
    remaining_pool = pool - flexible_spent
    daily = _q(max(remaining_pool, Decimal("0")) / days_left)

    if income <= obligations_total:
        status = "OBLIGATIONS_EXCEED_INCOME"
    elif remaining_pool < 0:
        status = "OVERSPENT"
    elif scale < 1:
        status = "GOALS_TOO_AGGRESSIVE"
    else:
        status = "ON_TRACK"

    return {
        "currency": currency,
        "period_start": period_start.isoformat(),
        "period_end": period_end.isoformat(),
        "days_left": days_left,
        "income": float(income),
        "obligations": [{"id": i, "name": n, "amount": float(a)} for i, n, a in obligations],
        "obligations_total": float(obligations_total),
        "goals": goal_rows,
        "goals_monthly_total": float(contributions_total),
        "daily_pool": float(_q(pool)),
        "spent_flexible": float(_q(flexible_spent)),
        "remaining_pool": float(_q(remaining_pool)),
        "daily_allowance": float(daily),
        "status": status,
    }
