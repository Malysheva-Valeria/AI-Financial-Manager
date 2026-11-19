"""Domain entities enforce the business rules themselves (no database, no framework)."""
from datetime import date
from decimal import Decimal

import pytest

from app.domain.errors import DomainValidationError
from app.domain.entities import Budget, DeviceToken, Goal, Obligation, Transaction, User
from app.domain.value_objects import BudgetCategory, TrackingMode, TransactionType

HASH = "x" * 60


def _tx(**overrides):
    fields = dict(user_id=1, amount=Decimal("-100"), description="Coffee",
                  category=BudgetCategory.WANTS, transaction_type=TransactionType.EXPENSE)
    fields.update(overrides)
    return Transaction(**fields)


def _budget(**overrides):
    fields = dict(user_id=1, monthly_income=Decimal("30000"), needs_allocated=Decimal("15000"),
                  wants_allocated=Decimal("9000"), savings_allocated=Decimal("6000"),
                  period_start_date=date(2026, 10, 1), period_end_date=date(2026, 10, 31))
    fields.update(overrides)
    return Budget(**fields)


class TestUser:
    def test_email_is_normalised(self):
        assert User(email="  Test@Example.COM ", password_hash=HASH).email == "test@example.com"

    @pytest.mark.parametrize("kwargs", [
        {"email": "not-an-email"},
        {"password_hash": "short"},
        {"mono_token": "   "},
        {"webhook_hash": "tooshort"},
        {"webhook_hash": "has-dashes-and-is-long-enough!"},
    ])
    def test_invalid_values_are_rejected(self, kwargs):
        fields = {"email": "a@b.c", "password_hash": HASH, **kwargs}
        with pytest.raises(ValueError):
            User(**fields)

    def test_defaults_and_monobank_connection(self):
        user = User(email="a@b.c", password_hash=HASH)
        assert user.tracking_mode is TrackingMode.MANUAL and not user.is_monobank_connected
        user.tracking_mode, user.mono_token = TrackingMode.AUTO_MONO, "encrypted"
        assert user.is_monobank_connected

    def test_repr_hides_secrets(self):
        user = User(email="a@b.c", password_hash=HASH, mono_token="secret-token")
        assert HASH not in repr(user) and "secret-token" not in repr(user)


class TestTransaction:
    def test_normalises_input(self):
        tx = _tx(description="  Coffee  ", currency="uah", amount=-12.5)
        assert (tx.description, tx.currency, tx.amount) == ("Coffee", "UAH", Decimal("12.5"))   # the sign is dropped: type gives the direction

    @pytest.mark.parametrize("kwargs", [{"amount": 0}, {"currency": "UA"}])
    def test_invalid_values_are_rejected(self, kwargs):
        with pytest.raises(ValueError):
            _tx(**kwargs)

    def test_user_edit_changes_what_was_given(self):
        tx = _tx()
        tx.apply_user_edit(amount=Decimal("-50"), description="Tea", category=BudgetCategory.NEEDS,
                           payment_method="CASH", transaction_date=date(2026, 10, 2))
        assert (tx.amount, tx.description, tx.category) == (Decimal("50"), "Tea", BudgetCategory.NEEDS)
        assert tx.payment_method == "CASH" and tx.transaction_date == date(2026, 10, 2)

    def test_bank_imported_amount_and_date_are_locked(self):
        tx = _tx(mono_transaction_id="abc", transaction_date=date(2026, 9, 1))
        tx.apply_user_edit(amount=Decimal("-5"), transaction_date=date(2026, 9, 9), description="Renamed")
        assert tx.amount == Decimal("100") and tx.transaction_date == date(2026, 9, 1)
        assert tx.description == "Renamed"

    def test_cash_withdrawal_cannot_be_set_by_the_user(self):
        tx = _tx()
        tx.apply_user_edit(payment_method="CASH_WITHDRAWAL")
        assert tx.payment_method == "CARD"

    def test_edit_cannot_make_it_invalid(self):
        with pytest.raises(ValueError):
            _tx().apply_user_edit(amount=0)


class TestBudget:
    def test_valid_budget(self):
        assert _budget().total_allocated == Decimal("30000")

    @pytest.mark.parametrize("kwargs", [
        {"monthly_income": Decimal("-5")},
        {"needs_allocated": Decimal("-1"), "wants_allocated": Decimal("16000")},
        {"period_end_date": date(2026, 10, 1)},
        {"savings_allocated": Decimal("1000")},  # allocations do not sum to the income
    ])
    def test_invalid_values_are_rejected(self, kwargs):
        with pytest.raises(ValueError):
            _budget(**kwargs)

    def test_one_uah_rounding_difference_is_tolerated(self):
        assert _budget(savings_allocated=Decimal("6000.99"))

    def test_reallocate_keeps_the_budget_valid(self):
        budget = _budget()
        budget.reallocate(Decimal("10000"), Decimal("5000"), Decimal("3000"), Decimal("2000"))
        assert budget.monthly_income == Decimal("10000")
        with pytest.raises(ValueError):
            budget.reallocate(Decimal("10000"), Decimal("1"), Decimal("1"), Decimal("1"))

    def test_covers(self):
        assert _budget().covers(date(2026, 10, 15)) and not _budget().covers(date(2026, 11, 1))


class TestObligationAndGoal:
    def test_obligation_rules(self):
        assert Obligation(user_id=1, name="  Rent ", amount=8000).name == "Rent"
        for bad in ({"name": ""}, {"amount": 0}, {"name": "x" * 101}):
            with pytest.raises(ValueError):
                Obligation(**{"user_id": 1, "name": "Rent", "amount": 1, **bad})

    def test_goal_progress(self):
        goal = Goal(user_id=1, name="Vacation", target_amount=10000)
        assert goal.remaining == Decimal("10000") and not goal.is_reached
        goal.contribute(Decimal("2500.50"))
        assert goal.saved_amount == Decimal("2500.50") and goal.remaining == Decimal("7499.50")
        goal.contribute(20000)
        assert goal.is_reached and goal.remaining == 0

    def test_goal_rules(self):
        goal = Goal(user_id=1, name="Vacation", target_amount=100)
        with pytest.raises(ValueError):
            goal.contribute(0)
        with pytest.raises(ValueError):
            Goal(user_id=1, name="Vacation", target_amount=0)
        with pytest.raises(ValueError):
            Goal(user_id=1, name="Vacation", target_amount=100, saved_amount=-1)


def test_device_token_must_not_be_blank():
    assert DeviceToken(user_id=1, token="abc").language == "uk"
    with pytest.raises(ValueError):
        DeviceToken(user_id=1, token=" ")


class TestDatabaseLimits:
    """Values that do not fit the NUMERIC columns are a client error, never a 500 from Postgres."""

    def test_rules_raise_the_domain_error(self):
        with pytest.raises(DomainValidationError):
            _tx(amount=0)
        assert issubclass(DomainValidationError, ValueError)

    def test_transaction_amount_limit(self):
        assert _tx(amount=Decimal("-99999999.99"))
        with pytest.raises(DomainValidationError, match="must not exceed"):
            _tx(amount=Decimal("1000000000"))

    def test_budget_income_limit(self):
        with pytest.raises(DomainValidationError, match="must not exceed"):
            _budget(monthly_income=Decimal("1000000000"), needs_allocated=Decimal("500000000"),
                    wants_allocated=Decimal("300000000"), savings_allocated=Decimal("200000000"))

    def test_obligation_and_goal_limits(self):
        with pytest.raises(DomainValidationError):
            Obligation(user_id=1, name="Rent", amount=Decimal("100000000"))
        assert Goal(user_id=1, name="House", target_amount=Decimal("5000000000"))
        with pytest.raises(DomainValidationError):
            Goal(user_id=1, name="House", target_amount=Decimal("10000000000"))

    def test_failed_contribution_leaves_the_goal_unchanged(self):
        goal = Goal(user_id=1, name="House", target_amount=Decimal("9999999999.99"), saved_amount=Decimal("9999999999"))
        with pytest.raises(DomainValidationError):
            goal.contribute(Decimal("5"))
        assert goal.saved_amount == Decimal("9999999999")


def test_transaction_allows_empty_description():
    """Rows written before descriptions were validated must still load."""
    from app.domain.entities import Transaction
    from app.domain.value_objects import BudgetCategory, TransactionType
    tx = Transaction(user_id=1, amount=10, description="  ", category=BudgetCategory.NEEDS,
                     transaction_type=TransactionType.EXPENSE)
    assert tx.description == ""


class TestOneSignForEveryAmount:
    @pytest.mark.parametrize("raw", [Decimal("-1500"), Decimal("1500"), "-1500", -1500.0])
    def test_negative_and_positive_input_are_stored_the_same(self, raw):
        assert _tx(amount=raw).amount == Decimal("1500")
