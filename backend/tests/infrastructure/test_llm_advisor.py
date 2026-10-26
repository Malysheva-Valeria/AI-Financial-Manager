"""LLMAdvisor without a model server: validation, fallbacks and the failure cooldown."""
import json

import httpx
import pytest
import redis

from app.infrastructure.external.circuit_breaker import CircuitBreaker
from app.infrastructure.external.llm_advisor import RulesOnlyAdvisor
from app.infrastructure.external.ollama_ai_service import OllamaAIService


class Clock:
    now = 100.0

    def __call__(self):
        return self.now


class _Reply:
    def __init__(self, text):
        self._text = text

    def raise_for_status(self):
        pass

    def json(self):
        return {"response": self._text}


class FakeServer:
    """Stands in for httpx.post: answers from a queue, or fails."""

    def __init__(self, monkeypatch, texts=None, error=None):
        self.texts, self.error, self.calls = list(texts or []), error, 0
        monkeypatch.setattr(httpx, "post", self)

    def __call__(self, url, json, timeout):
        self.calls += 1
        if self.error:
            raise self.error
        return _Reply(self.texts.pop(0))


@pytest.fixture
def service(monkeypatch):
    def no_redis(**kwargs):
        raise redis.RedisError("not running in tests")   # the real client waits on DNS/connect timeouts

    monkeypatch.setattr(redis, "Redis", no_redis)
    svc = OllamaAIService()
    svc._breaker = CircuitBreaker(60, clock=Clock())
    return svc


class TestCategorisation:
    @pytest.mark.parametrize("description, expected", [
        ("Сільпо на Хрещатику", "NEEDS"), ("Uber trip", "NEEDS"), ("Netflix", "WANTS"),
        ("Starbucks latte", "WANTS"), ("something unusual", None),
    ])
    def test_keyword_fallback_without_a_model(self, description, expected):
        advisor = RulesOnlyAdvisor()
        assert advisor.client is None and not advisor.is_available
        assert advisor.predict_category(description, 100) == expected

    def test_model_answer_is_validated_and_normalised(self, service, monkeypatch):
        FakeServer(monkeypatch, texts=[" wants \n"])
        assert service.predict_category("Cinema night", 300) == "WANTS"

    @pytest.mark.parametrize("junk", ["Продукти", "Інше", "I think this is NEEDS because", ""])
    def test_free_text_answers_fall_back_to_rules(self, service, monkeypatch, junk):
        FakeServer(monkeypatch, texts=[junk])
        assert service.predict_category("Netflix", 10) == "WANTS"
        FakeServer(monkeypatch, texts=[junk])
        assert service.predict_category("zzz", 10) is None


class TestFailureCooldown:
    def test_one_failure_switches_to_fallbacks_without_waiting_again(self, service, monkeypatch):
        server = FakeServer(monkeypatch, error=httpx.ConnectError("ollama is not running"))
        assert service.predict_category("Netflix", 10) == "WANTS"   # fell back
        assert server.calls == 1                                    # exactly one attempt, no retries
        assert service.is_available is False

        assert service.extract_plan_actions("rent 8000", {}) == {"actions": []}
        assert service.narrate_plan("hi", {"currency": "UAH", "income": 0, "obligations": [], "goals": [],
                                           "daily_allowance": 0, "remaining_pool": 0, "days_left": 1,
                                           "status": "ok", "top_expenses": []}, [], []) is None
        assert server.calls == 1                                    # the model was not touched again

    def test_recovers_after_the_cooldown(self, service, monkeypatch):
        clock = service._breaker._clock
        FakeServer(monkeypatch, error=RuntimeError("boom"))
        service.get_financial_advice("q", None)
        assert not service.is_available
        clock.now += 61
        server = FakeServer(monkeypatch, texts=["All good"])
        assert service.is_available
        assert service.get_financial_advice("q", None) == "All good" and server.calls == 1

    def test_plan_extraction_parses_json(self, service, monkeypatch):
        FakeServer(monkeypatch, texts=[json.dumps({"actions": [{"type": "add_obligation", "name": "Rent", "amount": 8000}]})])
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


PLAN = {"currency": "UAH", "status": "OK", "tone": "BUDDY", "purchase_question": True, "language": "uk"}


class TestNarrationIsOnlyPersonality:
    @pytest.mark.parametrize("text", ["Ви заощадите 99999 ₴!", "Ти маєш 3 дні", "Купуй, це 500 грн", "x" * 400, ""])
    def test_sentence_with_figures_or_too_long_is_discarded(self, service, monkeypatch, text):
        FakeServer(monkeypatch, texts=[text])
        assert service.narrate_plan("Чи можу купити телефон?", PLAN, [], []) is None

    def test_plain_sentence_is_kept_and_whitespace_normalised(self, service, monkeypatch):
        FakeServer(monkeypatch, texts=["  Ого,   гарна ідея!\n"])
        assert service.narrate_plan("Чи можу купити телефон?", PLAN, [], []) == "Ого, гарна ідея!"

    def test_reply_length_is_capped_for_speed(self, service, monkeypatch):
        sent = {}

        def post(url, json, timeout):
            sent.update(json)
            return _Reply("Добре")

        monkeypatch.setattr(httpx, "post", post)
        service.narrate_plan("привіт", PLAN, [], [])
        assert sent["options"]["num_predict"] == 90

    def test_english_sentence_for_a_ukrainian_user_is_discarded(self, service, monkeypatch):
        FakeServer(monkeypatch, texts=["Oh, that is a fantastic goal!"])
        assert service.narrate_plan("хочу відпустку", PLAN, [], []) is None

    def test_ukrainian_sentence_for_an_english_user_is_discarded(self, service, monkeypatch):
        FakeServer(monkeypatch, texts=["Гарна ідея!"])
        assert service.narrate_plan("hi", {**PLAN, "language": "en"}, [], []) is None


def test_buddy_prompt_carries_the_users_own_words_to_mirror(service, monkeypatch):
    sent = {}

    def post(url, json, timeout):
        sent.update(json)
        return _Reply("Ага")

    monkeypatch.setattr(httpx, "post", post)
    service.narrate_plan("шо там", {**PLAN, "style_samples": ["ало шо там по бабкам", "шо там"]}, [], [])
    assert "ало шо там по бабкам" in sent["prompt"] and "Mirror" in sent["prompt"]


def test_accountant_prompt_never_gets_style_samples(service, monkeypatch):
    sent = {}

    def post(url, json, timeout):
        sent.update(json)
        return _Reply("Добре")

    monkeypatch.setattr(httpx, "post", post)
    service.narrate_plan("привіт", {**PLAN, "tone": "ACCOUNTANT", "style_samples": ["привіт"]}, [], [])
    assert "HOW THIS USER WRITES" not in sent["prompt"]
