"""Tests for the 50/30/20 split and the safe-to-spend calculation."""
from decimal import Decimal

import pytest

from app.application.use_cases.budget.apply_50_30_20_rule import apply_50_30_20
from app.application.use_cases.budget.calculate_safe_spend import CalculateSafeSpendUseCase


# apply_50_30_20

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
        # needs absorbs the rounding so the parts sum to the income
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


# CalculateSafeSpendUseCase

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


class TestEditingCategoryLimits:
    @staticmethod
    def _budget(income, needs, wants, savings):
        from datetime import date
        from app.domain.entities import Budget
        return Budget(user_id=1, monthly_income=Decimal(income), needs_allocated=Decimal(needs),
                      wants_allocated=Decimal(wants), savings_allocated=Decimal(savings),
                      period_start_date=date(2026, 10, 1), period_end_date=date(2026, 10, 31))

    def test_standard_split_stays_standard_when_the_income_changes(self):
        from app.application.services.budget_service import BudgetService
        b = self._budget("10000", "5000", "3000", "2000")
        assert BudgetService._follow_income(b, Decimal("17000")) == (Decimal("8500.00"), Decimal("5100.00"), Decimal("3400.00"))

    def test_custom_split_keeps_its_ratios_when_the_income_changes(self):
        from app.application.services.budget_service import BudgetService
        b = self._budget("10000", "6000", "2000", "2000")
        assert BudgetService._follow_income(b, Decimal("20000")) == (Decimal("12000.00"), Decimal("4000.00"), Decimal("4000.00"))

    def test_a_zero_limit_survives_rounding(self):
        from app.application.services.budget_service import BudgetService
        b = self._budget("10000", "0", "6000", "4000")
        needs, wants, savings = BudgetService._follow_income(b, Decimal("333.33"))
        assert needs >= 0 and abs(needs + wants + savings - Decimal("333.33")) <= Decimal("1")

    def test_limits_must_be_sent_together_and_something_must_change(self):
        import pytest
        from pydantic import ValidationError
        from app.presentation.api.v1.schemas.budget_schema import BudgetUpdate
        with pytest.raises(ValidationError):
            BudgetUpdate(allocated_needs="5000")                       # one limit alone
        with pytest.raises(ValidationError):
            BudgetUpdate()                                              # nothing to change
        with pytest.raises(ValidationError):
            BudgetUpdate(allocated_needs="-1", allocated_wants="1", allocated_savings="1")
        assert BudgetUpdate(allocated_needs="6000", allocated_wants="2000", allocated_savings="2000")
        assert BudgetUpdate(monthly_income="17000")

    def test_limits_that_do_not_add_up_are_refused_by_the_entity(self):
        import pytest
        from app.domain.errors import DomainValidationError
        b = self._budget("10000", "5000", "3000", "2000")
        with pytest.raises(DomainValidationError):
            b.reallocate(Decimal("10000"), Decimal("5000"), Decimal("3000"), Decimal("1000"))
