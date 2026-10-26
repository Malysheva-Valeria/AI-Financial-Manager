import httpx
import pytest

from app.infrastructure.external.llm_advisor import AIUnavailableError, GenerationConfig
from app.infrastructure.external.ollama_ai_service import OllamaAIService


class _Reply:
    def __init__(self, text):
        self._text = text

    def raise_for_status(self):
        pass

    def json(self):
        return {"response": self._text}


@pytest.fixture
def service():
    return OllamaAIService()


def test_is_available_without_any_api_key(service):
    assert service.is_available


def test_json_mode_is_requested_for_plan_extraction(service, monkeypatch):
    sent = {}

    def fake_post(url, json, timeout):
        sent.update(json)
        return _Reply('{"actions": [{"type": "set_income", "amount": 17000}]}')

    monkeypatch.setattr(httpx, "post", fake_post)
    out = service.extract_plan_actions("змінити бюджет на 17000", {"obligations": [], "goals": [], "currency": "UAH"})
    assert out == {"actions": [{"type": "set_income", "amount": 17000}]}
    assert sent["format"] == "json" and sent["stream"] is False


def test_category_answer_with_punctuation_is_still_understood(service, monkeypatch):
    monkeypatch.setattr(httpx, "post", lambda url, json, timeout: _Reply("WANTS."))
    service._redis_available = False
    assert service.predict_category("кіно", 200.0) == "WANTS"


def test_failure_opens_the_breaker_and_falls_back(service, monkeypatch):
    def boom(url, json, timeout):
        raise httpx.ConnectError("ollama is not running")

    monkeypatch.setattr(httpx, "post", boom)
    service._redis_available = False
    assert "50/30/20" in service.get_financial_advice("можна кави?", None)   # rule-based answer
    with pytest.raises(AIUnavailableError):
        service._generate("x", GenerationConfig(temperature=0.1))
