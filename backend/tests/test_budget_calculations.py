"""
Tests for the app's most critical financial math:
  - apply_50_30_20() — how a paycheck gets split into needs/wants/savings
  - CalculateSafeSpendUseCase — how much is safe to spend today

These have real money implications if wrong, so edge cases (zero, negative,
huge amounts, rounding) get more attention than most of the codebase.
"""
from datetime import date, timedelta
from decimal import Decimal
from unittest.mock import MagicMock

import pytest

from app.application.use_cases.budget.apply_50_30_20_rule import apply_50_30_20
from app.application.use_cases.budget.calculate_safe_spend import CalculateSafeSpendUseCase
from app.infrastructure.persistence.transaction_model import (
    BudgetCategoryEnum,
    TransactionTypeEnum,
)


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

def _make_budget(
    wants_allocated=Decimal("9000.00"),
    period_start_date=None,
    period_end_date=None,
    currency="UAH",
):
    today = date.today()
    budget = MagicMock()
    budget.wants_allocated = wants_allocated
    budget.period_start_date = period_start_date or today.replace(day=1)
    budget.period_end_date = period_end_date or (today + timedelta(days=5))
    budget.currency = currency
    return budget


def _make_transaction(amount, category=BudgetCategoryEnum.WANTS,
                       transaction_type=TransactionTypeEnum.EXPENSE,
                       transaction_date=None):
    t = MagicMock()
    t.amount = Decimal(amount)
    t.category = category
    t.transaction_type = transaction_type
    t.transaction_date = transaction_date or date.today()
    return t


class TestCalculateSafeSpend:
    def setup_method(self):
        self.budget_repo = MagicMock()
        self.transaction_repo = MagicMock()
        self.use_case = CalculateSafeSpendUseCase(self.budget_repo, self.transaction_repo)

    def test_no_active_budget_returns_none(self):
        self.budget_repo.get_current.return_value = None
        result = self.use_case.execute(user_id=1)
        assert result is None

    def test_no_spending_yet_returns_full_daily_allocation(self):
        today = date.today()
        budget = _make_budget(
            wants_allocated=Decimal("300.00"),
            period_start_date=today,
            period_end_date=today + timedelta(days=2),  # 3 days left inclusive
        )
        self.budget_repo.get_current.return_value = budget
        self.transaction_repo.get_by_user.return_value = []

        result = self.use_case.execute(user_id=1)

        assert result["days_left"] == 3
        assert result["remaining_wants"] == 300.00
        assert result["safe_to_spend_daily"] == 100.00

    def test_spending_reduces_remaining_and_daily_amount(self):
        today = date.today()
        budget = _make_budget(
            wants_allocated=Decimal("300.00"),
            period_start_date=today,
            period_end_date=today + timedelta(days=2),
        )
        self.budget_repo.get_current.return_value = budget
        self.transaction_repo.get_by_user.return_value = [
            _make_transaction("60.00"),
        ]

        result = self.use_case.execute(user_id=1)

        assert result["remaining_wants"] == 240.00
        assert result["safe_to_spend_daily"] == 80.00

    def test_overspending_floors_to_zero_not_negative(self):
        today = date.today()
        budget = _make_budget(
            wants_allocated=Decimal("100.00"),
            period_start_date=today,
            period_end_date=today + timedelta(days=1),
        )
        self.budget_repo.get_current.return_value = budget
        self.transaction_repo.get_by_user.return_value = [
            _make_transaction("500.00"),
        ]

        result = self.use_case.execute(user_id=1)

        assert result["remaining_wants"] == 0.0
        assert result["safe_to_spend_daily"] == 0.0

    def test_ignores_needs_and_savings_transactions(self):
        today = date.today()
        budget = _make_budget(
            wants_allocated=Decimal("300.00"),
            period_start_date=today,
            period_end_date=today + timedelta(days=2),
        )
        self.budget_repo.get_current.return_value = budget
        self.transaction_repo.get_by_user.return_value = [
            _make_transaction("50.00", category=BudgetCategoryEnum.NEEDS),
            _make_transaction("50.00", category=BudgetCategoryEnum.SAVINGS),
        ]

        result = self.use_case.execute(user_id=1)

        # Neither NEEDS nor SAVINGS spending should touch the WANTS-only calc
        assert result["remaining_wants"] == 300.00

    def test_ignores_income_transactions(self):
        today = date.today()
        budget = _make_budget(
            wants_allocated=Decimal("300.00"),
            period_start_date=today,
            period_end_date=today + timedelta(days=2),
        )
        self.budget_repo.get_current.return_value = budget
        self.transaction_repo.get_by_user.return_value = [
            _make_transaction("50.00", category=BudgetCategoryEnum.WANTS,
                               transaction_type=TransactionTypeEnum.INCOME),
        ]

        result = self.use_case.execute(user_id=1)

        assert result["remaining_wants"] == 300.00

    def test_ignores_transactions_outside_budget_period(self):
        today = date.today()
        budget = _make_budget(
            wants_allocated=Decimal("300.00"),
            period_start_date=today,
            period_end_date=today + timedelta(days=2),
        )
        self.budget_repo.get_current.return_value = budget
        self.transaction_repo.get_by_user.return_value = [
            _make_transaction("50.00", transaction_date=today - timedelta(days=10)),
        ]

        result = self.use_case.execute(user_id=1)

        assert result["remaining_wants"] == 300.00

    def test_last_day_of_period_has_one_day_left_not_zero(self):
        # period_end_date == today: (0 days difference) + 1 = 1 day left, never 0
        # (which would otherwise divide by zero).
        today = date.today()
        budget = _make_budget(
            wants_allocated=Decimal("50.00"),
            period_start_date=today,
            period_end_date=today,
        )
        self.budget_repo.get_current.return_value = budget
        self.transaction_repo.get_by_user.return_value = []

        result = self.use_case.execute(user_id=1)

        assert result["days_left"] == 1
        assert result["safe_to_spend_daily"] == 50.00
