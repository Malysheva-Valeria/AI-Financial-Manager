"""
Tests for: validate-purchase, spending summary, budget history.
"""
from datetime import date
from decimal import Decimal
from unittest.mock import MagicMock

import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.application.services.advisor_service import AdvisorService
from app.application.use_cases.advisor.validate_purchase import ValidatePurchaseUseCase
from app.application.use_cases.transactions.spending_summary import SpendingSummaryUseCase
from app.infrastructure.persistence.transaction_model import TransactionModel
from app.domain.value_objects.budget_category import BudgetCategory
from app.domain.value_objects.transaction_type import TransactionType
from app.infrastructure.persistence.user_model import UserModel
from app.presentation.api.dependencies import (
    get_advisor_service,
    get_budget_service,
    get_current_user,
    get_transaction_service,
)

client = TestClient(app)

SNAPSHOT = {
    "safe_to_spend_daily": 100.0,
    "currency": "UAH",
    "days_left": 10,
    "remaining_wants": 1000.0,
}


class TestValidatePurchaseUseCase:
    uc = ValidatePurchaseUseCase()

    def test_no_budget_returns_none(self):
        assert self.uc.execute(Decimal("10"), None) is None

    def test_within_daily_limit_is_ok(self):
        r = self.uc.execute(Decimal("100"), SNAPSHOT)
        assert r["verdict"] == "OK"
        assert r["remaining_wants_after"] == 900.0
        assert r["safe_to_spend_daily_after"] == 90.0

    def test_above_daily_but_within_month_is_caution(self):
        r = self.uc.execute(Decimal("400"), SNAPSHOT)
        assert r["verdict"] == "CAUTION"
        assert r["safe_to_spend_daily_after"] == 60.0

    def test_exactly_remaining_is_caution_not_rejected(self):
        r = self.uc.execute(Decimal("1000"), SNAPSHOT)
        assert r["verdict"] == "CAUTION"
        assert r["remaining_wants_after"] == 0.0

    def test_above_remaining_is_not_recommended_and_floors_at_zero(self):
        r = self.uc.execute(Decimal("1000.01"), SNAPSHOT)
        assert r["verdict"] == "NOT_RECOMMENDED"
        assert r["remaining_wants_after"] == 0.0
        assert r["safe_to_spend_daily_after"] == 0.0


def _tx(amount, ttype, category, day):
    return TransactionModel(
        user_id=1,
        amount=Decimal(str(amount)),
        description="x",
        category=category,
        transaction_type=ttype,
        transaction_date=day,
    )


class TestSpendingSummaryUseCase:
    def test_aggregates_income_expense_category_and_day(self):
        repo = MagicMock()
        repo.get_by_user_between.return_value = [
            _tx(-200, TransactionType.EXPENSE, BudgetCategory.NEEDS, date(2026, 9, 2)),
            _tx(-50, TransactionType.EXPENSE, BudgetCategory.WANTS, date(2026, 9, 2)),
            _tx(30, TransactionType.EXPENSE, BudgetCategory.WANTS, date(2026, 9, 1)),
            _tx(1000, TransactionType.INCOME, BudgetCategory.SAVINGS, date(2026, 9, 1)),
        ]
        r = SpendingSummaryUseCase(repo).execute(1, date(2026, 9, 1), date(2026, 9, 30))
        assert r["total_income"] == 1000.0
        assert r["total_expense"] == 280.0
        assert r["net"] == 720.0
        assert r["expense_by_category"] == {"NEEDS": 200.0, "WANTS": 80.0, "SAVINGS": 0.0}
        assert r["daily_expenses"] == [
            {"date": "2026-09-01", "amount": 30.0},
            {"date": "2026-09-02", "amount": 250.0},
        ]

    def test_empty_range(self):
        repo = MagicMock()
        repo.get_by_user_between.return_value = []
        r = SpendingSummaryUseCase(repo).execute(1, date(2026, 9, 1), date(2026, 9, 30))
        assert r["total_expense"] == 0.0
        assert r["daily_expenses"] == []


@pytest.fixture
def authed():
    user = UserModel(id=1, email="t@example.com", password_hash="x" * 60, tracking_mode="MANUAL")

    async def _user():
        return user

    app.dependency_overrides[get_current_user] = _user
    yield
    app.dependency_overrides.clear()


class TestEndpoints:
    def test_validate_purchase_ok(self, authed):
        budget = MagicMock()
        budget.get_safe_to_spend.return_value = SNAPSHOT
        app.dependency_overrides[get_advisor_service] = lambda: AdvisorService(MagicMock(), budget)
        r = client.post("/api/v1/advisor/validate-purchase", json={"amount": 50})
        assert r.status_code == 200
        assert r.json()["verdict"] == "OK"

    def test_validate_purchase_no_budget_404(self, authed):
        budget = MagicMock()
        budget.get_safe_to_spend.return_value = None
        app.dependency_overrides[get_advisor_service] = lambda: AdvisorService(MagicMock(), budget)
        r = client.post("/api/v1/advisor/validate-purchase", json={"amount": 50})
        assert r.status_code == 404

    @pytest.mark.parametrize("amount", [0, -5])
    def test_validate_purchase_rejects_non_positive(self, authed, amount):
        r = client.post("/api/v1/advisor/validate-purchase", json={"amount": amount})
        assert r.status_code == 422

    def test_budget_history(self, authed):
        svc = MagicMock()
        svc.list_budgets.return_value = []
        app.dependency_overrides[get_budget_service] = lambda: svc
        r = client.get("/api/v1/budgets/")
        assert r.status_code == 200
        assert r.json() == []
        svc.list_budgets.assert_called_once_with(1)

    def test_summary_endpoint(self, authed):
        svc = MagicMock()
        svc.get_summary.return_value = {
            "start_date": "2026-09-01", "end_date": "2026-09-30",
            "total_income": 0.0, "total_expense": 0.0, "net": 0.0,
            "expense_by_category": {"NEEDS": 0.0, "WANTS": 0.0, "SAVINGS": 0.0},
            "daily_expenses": [],
        }
        app.dependency_overrides[get_transaction_service] = lambda: svc
        r = client.get("/api/v1/transactions/summary?start=2026-09-01&end=2026-09-30")
        assert r.status_code == 200
        svc.get_summary.assert_called_once_with(1, date(2026, 9, 1), date(2026, 9, 30))

    def test_summary_rejects_inverted_and_huge_ranges(self, authed):
        assert client.get("/api/v1/transactions/summary?start=2026-09-30&end=2026-09-01").status_code == 422
        assert client.get("/api/v1/transactions/summary?start=2020-01-01&end=2026-09-01").status_code == 422
