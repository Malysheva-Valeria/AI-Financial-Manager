"""
Tests for the app's most critical financial math:
  - apply_50_30_20() — how a paycheck gets split into needs/wants/savings
  - CalculateSafeSpendUseCase — how much is safe to spend today

These have real money implications if wrong, so edge cases (zero, negative,
huge amounts, rounding) get more attention than most of the codebase.
"""
from decimal import Decimal

import pytest

from app.application.use_cases.budget.apply_50_30_20_rule import apply_50_30_20
from app.application.use_cases.budget.calculate_safe_spend import CalculateSafeSpendUseCase


# ---------------------------------------------------------------------------
# apply_50_30_20
# ---------------------------------------------------------------------------

class TestApply503020:
    def test_typical_income_splits_exactly(self):
        needs, wants, savings = apply_50_30_20(Decimal("30000.00"))
        assert needs == Decimal("15000.00")
        assert wants == Decimal("9000.00")
        assert savings == Decimal("6000.00")

    def test_zero_income_returns_all_zero(self):
        needs, wants, savings = apply_50_30_20(Decimal("0"))
        assert (needs, wants, savings) == (Decimal("0.00"), Decimal("0.00"), Decimal("0.00"))

    def test_negative_income_raises(self):
        with pytest.raises(ValueError):
            apply_50_30_20(Decimal("-100"))

    def test_very_large_income_still_sums_exactly(self):
        income = Decimal("123456789.99")
        needs, wants, savings = apply_50_30_20(income)
        assert needs + wants + savings == income

    def test_needs_absorbs_rounding_remainder(self):
        # 33.33 * 0.30 = 9.999 -> rounds to 10.00; 33.33 * 0.20 = 6.666 -> rounds to 6.67.
        # needs must absorb whatever's left so the three always sum back to income exactly,
        # regardless of how wants/savings independently round.
        income = Decimal("33.33")
        needs, wants, savings = apply_50_30_20(income)
        assert wants == Decimal("10.00")
        assert savings == Decimal("6.67")
        assert needs == Decimal("16.66")
        assert needs + wants + savings == income

    @pytest.mark.parametrize("income", [
        "0.01", "1", "7.77", "999.99", "50000.50", "1000000.01",
    ])
    def test_sum_always_equals_income_for_arbitrary_amounts(self, income):
        income = Decimal(income)
        needs, wants, savings = apply_50_30_20(income)
        assert needs + wants + savings == income
        # None of the three legs should ever go negative for a non-negative income.
        assert needs >= 0 and wants >= 0 and savings >= 0

    def test_result_amounts_are_cent_precision(self):
        needs, wants, savings = apply_50_30_20(Decimal("100.005"))
        for amount in (needs, wants, savings):
            # exponent of -2 means exactly two decimal places (cents)
            assert amount.as_tuple().exponent == -2


# ---------------------------------------------------------------------------
# CalculateSafeSpendUseCase
# ---------------------------------------------------------------------------

class TestCalculateSafeSpend:
    def test_no_active_budget_returns_none(self):
        assert CalculateSafeSpendUseCase(lambda user_id: None).execute(user_id=1) is None

    def test_matches_the_plan_daily_allowance(self):
        plan = {"daily_allowance": 312.5, "currency": "UAH", "days_left": 8, "remaining_pool": 2500.0}

        result = CalculateSafeSpendUseCase(lambda user_id: plan).execute(user_id=1)

        assert result == {
            "safe_to_spend_daily": 312.5,
            "currency": "UAH",
            "days_left": 8,
            "remaining_month": 2500.0,
            "remaining_wants": 2500.0,
        }


def test_budget_update_rejects_more_than_two_decimals():
    import pytest
    from pydantic import ValidationError
    from app.presentation.api.v1.schemas.budget_schema import BudgetUpdate
    with pytest.raises(ValidationError):
        BudgetUpdate(monthly_income="12.345")
    from decimal import Decimal
    assert BudgetUpdate(monthly_income="12.35").monthly_income == Decimal("12.35")
