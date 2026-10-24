"""GeminiAIService without the network: validation, fallbacks, and the failure cooldown."""
import json
from types import SimpleNamespace

import pytest
import redis

from app.infrastructure.external.circuit_breaker import CircuitBreaker
from app.infrastructure.external.gemini_ai_service import GeminiAIService


class Clock:
    now = 100.0

    def __call__(self):
        return self.now


class FakeModels:
    def __init__(self, texts=None, error=None):
        self.texts, self.error, self.calls = list(texts or []), error, 0

    def generate_content(self, model, contents, config):
        self.calls += 1
        if self.error:
            raise self.error
        return SimpleNamespace(text=self.texts.pop(0))


@pytest.fixture
def service(monkeypatch):
    monkeypatch.setenv("GOOGLE_API_KEY", "")

    def no_redis(**kwargs):
        raise redis.RedisError("not running in tests")   # the real client waits on DNS/connect timeouts

    monkeypatch.setattr(redis, "Redis", no_redis)
    svc = GeminiAIService()
    svc._breaker = CircuitBreaker(60, clock=Clock())
    return svc


def with_model(service, **kwargs):
    models = FakeModels(**kwargs)
    service.client = SimpleNamespace(models=models)
    return models


class TestCategorisation:
    @pytest.mark.parametrize("description, expected", [
        ("Сільпо на Хрещатику", "NEEDS"), ("Uber trip", "NEEDS"), ("Netflix", "WANTS"),
        ("Starbucks latte", "WANTS"), ("something unusual", None),
    ])
    def test_keyword_fallback_without_a_model(self, service, description, expected):
        assert service.client is None
        assert service.predict_category(description, 100) == expected

    def test_model_answer_is_validated_and_normalised(self, service):
        with_model(service, texts=[" wants \n"])
        assert service.predict_category("Cinema night", 300) == "WANTS"

    @pytest.mark.parametrize("junk", ["Продукти", "Інше", "I think this is NEEDS because", ""])
    def test_free_text_answers_fall_back_to_rules(self, service, junk):
        with_model(service, texts=[junk])
        assert service.predict_category("Netflix", 10) == "WANTS"
        with_model(service, texts=[junk])
        assert service.predict_category("zzz", 10) is None


class TestFailureCooldown:
    def test_one_failure_switches_to_fallbacks_without_waiting_again(self, service):
        models = with_model(service, error=RuntimeError("503 UNAVAILABLE"))
        assert service.predict_category("Netflix", 10) == "WANTS"   # fell back
        assert models.calls == 1                                    # exactly one attempt, no retries
        assert service.is_available is False

        assert service.extract_plan_actions("rent 8000", {}) == {"actions": []}
        assert service.narrate_plan("hi", {"currency": "UAH", "income": 0, "obligations": [], "goals": [],
                                           "daily_allowance": 0, "remaining_pool": 0, "days_left": 1,
                                           "status": "ok", "top_expenses": []}, [], []) is None
        assert models.calls == 1                                    # the model was not touched again

    def test_recovers_after_the_cooldown(self, service):
        clock = service._breaker._clock
        with_model(service, error=RuntimeError("boom"))
        service.get_financial_advice("q", None)
        assert not service.is_available
        clock.now += 61
        models = with_model(service, texts=["All good"])
        assert service.is_available
        assert service.get_financial_advice("q", None) == "All good" and models.calls == 1

    def test_plan_extraction_parses_json(self, service):
        with_model(service, texts=[json.dumps({"actions": [{"type": "add_obligation", "name": "Rent", "amount": 8000}]})])
        out = service.extract_plan_actions("rent 8000", {"obligations": [], "goals": []})
        assert out["actions"][0]["name"] == "Rent"


def test_breaker():
    clock = Clock()
    breaker = CircuitBreaker(10, clock=clock)
    assert not breaker.is_open
    breaker.record_failure()
    assert breaker.is_open
    clock.now += 11
    assert not breaker.is_open
    breaker.record_failure()
    breaker.record_success()
    assert not breaker.is_open
