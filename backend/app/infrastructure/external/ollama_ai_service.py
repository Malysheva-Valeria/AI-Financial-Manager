"""The advisor's words from a local model served by Ollama: no cloud account, no API key, no quota.

Prompts, caching, fallbacks and the "AI never computes money" rule live in LLMAdvisor; this class is the
transport. Ollama runs on the host (it uses the Mac's GPU), the API container reaches it over HTTP.
"""
from types import SimpleNamespace

import httpx
import structlog

from app.core.config import settings
from app.infrastructure.external.circuit_breaker import CircuitBreaker
from app.infrastructure.external.llm_advisor import (
    BREAKER_COOLDOWN_SECONDS,
    AIUnavailableError,
    GenerationConfig,
    LLMAdvisor,
)

logger = structlog.get_logger()

KEEP_LOADED = "30m"   # the first call after a pause loads the model into memory, which takes seconds


class OllamaAIService(LLMAdvisor):
    def __init__(self):
        self.client = object()   # "a model is configured": the base class only checks that it is not None
        self._init_redis()
        self.model_name = settings.ollama_model
        self._breaker = CircuitBreaker(BREAKER_COOLDOWN_SECONDS)
        self.rate_limit_token_bucket_key = "ollama_rate_limit"
        self.max_requests_per_minute = 600   # a local model has no quota; this only stops a runaway loop

    def warm_up(self) -> None:
        """Load the model into memory now: the first request after a pause would otherwise wait ~10 s for it."""
        try:
            self._generate("ok", GenerationConfig(temperature=0.0, max_tokens=1))
        except Exception as exc:   # Ollama may simply not be running; the rules answer meanwhile
            logger.warning("ollama_warmup_failed", error=str(exc))

    def _generate(self, prompt: str, config: GenerationConfig):
        """One attempt with a timeout and a cooldown after a failure."""
        if self._breaker.is_open:
            raise AIUnavailableError("Ollama cooling down after a failure")
        body = {
            "model": self.model_name,
            "prompt": prompt,
            "stream": False,
            "keep_alive": KEEP_LOADED,
            "options": {"temperature": config.temperature},
        }
        if config.max_tokens:
            body["options"]["num_predict"] = config.max_tokens
        if config.json:
            body["format"] = "json"
        try:
            response = httpx.post(f"{settings.ollama_url}/api/generate", json=body,
                                  timeout=settings.ollama_timeout_seconds)
            response.raise_for_status()
            text = response.json()["response"]
        except Exception:
            self._breaker.record_failure()
            raise
        self._breaker.record_success()
        return SimpleNamespace(text=text)
