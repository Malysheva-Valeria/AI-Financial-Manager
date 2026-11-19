from decimal import Decimal

from app.application.use_cases.budget.apply_50_30_20_rule import apply_50_30_20
from app.domain.entities import Budget
from app.domain.value_objects.money import round_money


def follow_income(budget: Budget, income: Decimal) -> tuple[Decimal, Decimal, Decimal]:
    """The category limits for a new income: the standard 50/30/20 stays standard, a custom split keeps its ratios.
    One rule for every way the income changes (PATCH /budgets/{id} and the plan chat)."""
    old = budget.monthly_income
    if (budget.needs_allocated, budget.wants_allocated, budget.savings_allocated) == apply_50_30_20(old):
        return apply_50_30_20(income)
    wants = round_money(income * budget.wants_allocated / old)
    savings = round_money(income * budget.savings_allocated / old)
    needs = max(round_money(income) - wants - savings, round_money(0))   # rounding must not push a zero limit below 0
    return needs, wants, savings
