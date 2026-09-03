"""
Tests for the Advisor feature:
  - POST /api/v1/advisor/advice endpoint
  - AdvisorService
  - GeminiAIService.get_financial_advice (fallback path)
"""
import pytest
from unittest.mock import MagicMock, patch
from fastapi.testclient import TestClient

from app.main import app
from app.presentation.api.dependencies import (
    get_advisor_service,
    get_current_user,
)
from app.infrastructure.persistence.user_model import UserModel
from app.application.services.advisor_service import AdvisorService
from app.infrastructure.external.gemini_ai_service import GeminiAIService
from app.presentation.api.v1.schemas.advisor_schema import AdviceRequest, AdviceResponse

client = TestClient(app)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _make_user(user_id: int = 1, email: str = "test@example.com") -> UserModel:
    return UserModel(id=user_id, email=email, password_hash="hashed", tracking_mode="MANUAL")


def _auth_override(user: UserModel):
    async def _override():
        return user
    return _override


# ---------------------------------------------------------------------------
# Schema tests
# ---------------------------------------------------------------------------

class TestAdviceSchema:
    def test_advice_request_valid(self):
        req = AdviceRequest(question="Can I buy shoes?")
        assert req.question == "Can I buy shoes?"

    def test_advice_request_empty_raises(self):
        with pytest.raises(Exception):
            AdviceRequest(question="")

    def test_advice_request_too_long_raises(self):
        with pytest.raises(Exception):
            AdviceRequest(question="x" * 501)

    def test_advice_response_fields(self):
        resp = AdviceResponse(advice="Save more.", currency="UAH")
        assert resp.advice == "Save more."
        assert resp.safe_to_spend_daily is None
        assert resp.currency == "UAH"

    def test_advice_response_with_context(self):
        resp = AdviceResponse(advice="Ok.", safe_to_spend_daily=150.0, currency="UAH")
        assert resp.safe_to_spend_daily == 150.0


# ---------------------------------------------------------------------------
# GeminiAIService unit tests (no API key → rule-based path)
# ---------------------------------------------------------------------------

class TestGeminiFinancialAdvice:
    def setup_method(self):
        # GeminiAIService.__init__ reads GOOGLE_API_KEY; without it self.client = None.
        # Force it to None regardless of the environment (a real key in .env would
        # otherwise send these "rule-based fallback" tests to the live Gemini API,
        # making them nondeterministic depending on process env / test order).
        self.svc = GeminiAIService()
        self.svc.client = None

    def test_returns_string(self):
        result = self.svc.get_financial_advice("How should I budget?", None)
        assert isinstance(result, str)
        assert len(result) > 0

    def test_rule_based_with_context_mentions_amount(self):
        context = {"safe_to_spend_daily": 200.0, "remaining_wants": 2000.0, "currency": "UAH"}
        result = self.svc.get_financial_advice("Can I eat out?", context)
        assert "200.00" in result
        assert "UAH" in result

    def test_rule_based_without_context_mentions_5030_20(self):
        result = self.svc.get_financial_advice("Give me advice", None)
        assert "50/30/20" in result or "50%" in result or "savings" in result.lower()

    def test_rule_based_no_context_is_generic(self):
        result = self.svc._rule_based_advice(None, "UAH")
        assert "50/30/20" in result or "savings" in result.lower()

    def test_rule_based_with_context_values(self):
        result = self.svc._rule_based_advice(150.0, "UAH")
        assert "150.00" in result
        assert "UAH" in result


# ---------------------------------------------------------------------------
# AdvisorService unit tests
# ---------------------------------------------------------------------------

class TestAdvisorService:
    def _make_service(self, budget_ctx, advice_text="Great advice"):
        mock_budget = MagicMock()
        mock_budget.get_safe_to_spend.return_value = budget_ctx

        mock_ai = MagicMock()
        mock_ai.get_financial_advice.return_value = advice_text

        return AdvisorService(ai_service=mock_ai, budget_service=mock_budget), mock_budget, mock_ai

    def test_get_advice_with_budget_context(self):
        ctx = {"safe_to_spend_daily": 150.0, "remaining_wants": 1800.0, "currency": "UAH"}
        svc, mock_budget, mock_ai = self._make_service(budget_ctx=ctx)

        result = svc.get_advice(user_id=1, question="Can I buy shoes?")

        mock_budget.get_safe_to_spend.assert_called_once_with(1)
        mock_ai.get_financial_advice.assert_called_once_with("Can I buy shoes?", ctx)
        assert result["advice"] == "Great advice"
        assert result["safe_to_spend_daily"] == 150.0
        assert result["currency"] == "UAH"

    def test_get_advice_no_budget_returns_none_context(self):
        svc, mock_budget, mock_ai = self._make_service(budget_ctx=None)

        result = svc.get_advice(user_id=2, question="Help me save")

        mock_ai.get_financial_advice.assert_called_once_with("Help me save", None)
        assert result["safe_to_spend_daily"] is None
        assert result["currency"] == "UAH"

    def test_get_advice_passes_full_context_to_ai(self):
        ctx = {"safe_to_spend_daily": 75.5, "remaining_wants": 900.0, "currency": "USD"}
        svc, _, mock_ai = self._make_service(budget_ctx=ctx)

        svc.get_advice(user_id=1, question="test")

        call_args = mock_ai.get_financial_advice.call_args
        assert call_args[0][1] == ctx


# ---------------------------------------------------------------------------
# Endpoint integration tests (mocked deps)
# ---------------------------------------------------------------------------

class TestAdvisorEndpoint:
    def setup_method(self):
        app.dependency_overrides = {}

    def teardown_method(self):
        app.dependency_overrides = {}

    def _setup_mocks(self, advice="You can afford it.", safe_to_spend=150.0):
        user = _make_user()
        app.dependency_overrides[get_current_user] = _auth_override(user)

        mock_service = MagicMock(spec=AdvisorService)
        mock_service.get_advice.return_value = {
            "advice": advice,
            "safe_to_spend_daily": safe_to_spend,
            "currency": "UAH",
        }
        app.dependency_overrides[get_advisor_service] = lambda: mock_service
        return mock_service

    def test_advice_success_with_budget(self):
        mock_svc = self._setup_mocks()

        response = client.post(
            "/api/v1/advisor/advice",
            json={"question": "Can I buy new shoes for 1500 UAH?"},
        )

        assert response.status_code == 200
        data = response.json()
        assert data["advice"] == "You can afford it."
        assert data["safe_to_spend_daily"] == 150.0
        assert data["currency"] == "UAH"
        mock_svc.get_advice.assert_called_once()

    def test_advice_success_no_budget(self):
        self._setup_mocks(safe_to_spend=None)

        response = client.post(
            "/api/v1/advisor/advice",
            json={"question": "How do I save money?"},
        )

        assert response.status_code == 200
        data = response.json()
        assert data["safe_to_spend_daily"] is None

    def test_advice_empty_question_returns_422(self):
        self._setup_mocks()

        response = client.post(
            "/api/v1/advisor/advice",
            json={"question": ""},
        )

        assert response.status_code == 422

    def test_advice_question_too_long_returns_422(self):
        self._setup_mocks()

        response = client.post(
            "/api/v1/advisor/advice",
            json={"question": "x" * 501},
        )

        assert response.status_code == 422

    def test_advice_missing_question_returns_422(self):
        self._setup_mocks()

        response = client.post("/api/v1/advisor/advice", json={})

        assert response.status_code == 422

    def test_advice_unauthorized_returns_401(self):
        # No dependency override → real auth will fail without token
        response = client.post(
            "/api/v1/advisor/advice",
            json={"question": "Can I spend?"},
        )

        assert response.status_code == 401

    def test_advice_passes_question_to_service(self):
        mock_svc = self._setup_mocks()

        client.post(
            "/api/v1/advisor/advice",
            json={"question": "Чи можу я купити ноутбук?"},
        )

        # endpoint calls service.get_advice(user_id, question) — positional args
        call_args = mock_svc.get_advice.call_args
        positional = call_args[0]
        assert positional[1] == "Чи можу я купити ноутбук?"

    def test_advice_passes_user_id_to_service(self):
        mock_svc = self._setup_mocks()

        client.post(
            "/api/v1/advisor/advice",
            json={"question": "test question"},
        )

        call_args = mock_svc.get_advice.call_args
        positional = call_args[0]
        assert positional[0] == 1
