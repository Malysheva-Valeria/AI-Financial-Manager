from decimal import Decimal

import pytest

from app.domain.value_objects import BudgetCategory, TrackingMode, TransactionSource, TransactionType
from app.domain.value_objects.money import Money, round_money
from app.domain.value_objects.payment_method import PaymentMethod


class TestMoney:
    def test_rounds_half_up_to_cents(self):
        assert round_money("2.675") == Decimal("2.68")
        assert round_money(1) == Decimal("1.00")
        assert round_money(0.1 + 0.2) == Decimal("0.30")

    def test_arithmetic_and_currency(self):
        assert Money(10) + Money("5.5") == Money("15.50")
        assert Money(10) - Money(4) == Money(6)
        with pytest.raises(ValueError):
            Money(1, "UAH") + Money(1, "USD")

    def test_positive_parses_user_input(self):
        assert Money.positive("250.126").amount == Decimal("250.13")
        for bad in (0, -5, "abc", None):
            with pytest.raises(ValueError):
                Money.positive(bad)


class TestParsers:
    def test_budget_category(self):
        assert BudgetCategory.parse(" wants ") is BudgetCategory.WANTS
        assert BudgetCategory.parse("nonsense") is BudgetCategory.NEEDS
        assert BudgetCategory.parse(None, default=BudgetCategory.SAVINGS) is BudgetCategory.SAVINGS

    def test_transaction_type_defaults_to_expense(self):
        assert TransactionType.parse("income") is TransactionType.INCOME
        assert TransactionType.parse("whatever") is TransactionType.EXPENSE

    def test_transaction_source_accepts_legacy_client_values(self):
        assert TransactionSource.parse("CARD_AUTO") is TransactionSource.MONOBANK
        assert TransactionSource.parse("CASH_MANUAL") is TransactionSource.MANUAL

    def test_payment_method_resolution(self):
        assert PaymentMethod.resolve() is PaymentMethod.CARD
        assert PaymentMethod.resolve(source="CASH_MANUAL") is PaymentMethod.CASH
        assert PaymentMethod.resolve("cash_withdrawal") is PaymentMethod.CASH_WITHDRAWAL
        assert PaymentMethod.resolve("bogus", "MONOBANK") is PaymentMethod.CARD

    def test_tracking_mode(self):
        assert TrackingMode.AUTO_MONO.is_automatic and not TrackingMode.MANUAL.is_automatic
