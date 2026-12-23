import re
import hashlib
import structlog
from dataclasses import dataclass
from typing import Optional

import redis
from redis.backoff import NoBackoff
from redis.retry import Retry

from app.core.config import settings
from app.domain.interfaces.ai_service import IAIAdvisor
from app.infrastructure.external.circuit_breaker import CircuitBreaker
from app.shared.helpers import today

logger = structlog.get_logger()

# A chat turn makes two model calls and the user is waiting: fail fast and use the rule-based fallbacks.
BREAKER_COOLDOWN_SECONDS = 60.0


@dataclass(frozen=True)
class GenerationConfig:
    temperature: float
    json: bool = False   # ask the model for a JSON object
    max_tokens: Optional[int] = None


TONE_STYLES = {
    "ACCOUNTANT": "Style: a calm, precise accountant. Address the user formally (Ви / you), dry and factual, no jokes.",
    "BUDDY": ("Style: a close friend who is good with money. Address the user informally (ти / you), casual and "
              "teasing; you may playfully tease a wasteful purchase, but no slurs and no real insults. "
              "Never reuse the same joke twice."),
}


def tone_style(tone: Optional[str]) -> str:
    return TONE_STYLES.get((tone or "ACCOUNTANT").upper(), TONE_STYLES["ACCOUNTANT"])


class AIUnavailableError(Exception):
    """Raised when the model failed recently; callers use the fallback."""


class LLMAdvisor(IAIAdvisor):
    """Model-agnostic advisor: prompts, validation, caching and rule-based fallbacks.
    Subclasses implement _generate; the model never computes money."""

    client = None
    model_name = ""
    rate_limit_token_bucket_key = "ai_rate_limit"
    max_requests_per_minute = 10

    def _init_redis(self) -> None:
        """Redis caches categories and counts model calls; the service works without it."""
        try:
            self.redis_client = redis.Redis(
                host=settings.redis_host, port=settings.redis_port, db=0, decode_responses=True,
                socket_connect_timeout=0.2, socket_timeout=0.5, retry=Retry(NoBackoff(), 0),
            )
            self.redis_client.ping()
            self._redis_available = True
        except redis.RedisError as e:
            logger.warning("redis_unavailable", error=str(e))
            self._redis_available = False
            self.redis_client = None

    @property
    def is_available(self) -> bool:
        return self.client is not None and not self._breaker.is_open

    def _generate(self, prompt: str, config: GenerationConfig):
        """The only place that talks to the model; returns an object with `.text`."""
        raise NotImplementedError

    def _check_rate_limit(self) -> bool:
        """Redis counter; True if the call is allowed."""
        if not self._redis_available:
            return True # If no Redis, ignore rate limiting
            
        current_count = self.redis_client.incr(self.rate_limit_token_bucket_key)
        if current_count == 1:
            self.redis_client.expire(self.rate_limit_token_bucket_key, 60) # Reset every minute
            
        if current_count > self.max_requests_per_minute:
            logger.warning("ai_rate_limit_exceeded")
            return False
        return True

    def _get_cache_key(self, description: str, amount: float) -> str:
        cache_str = f"{description.lower()}{amount}"
        return hashlib.md5(cache_str.encode()).hexdigest()

    _NEEDS_WORDS = ("сільпо", "silpo", "atb", "атб", "novus", "varus", "магазин", "аптек", "pharmacy",
                    "uber", "bolt", "taxi", "таксі", "метро", "комунал", "оренд", "інтернет")
    _WANTS_WORDS = ("movie", "cinema", "кіно", "netflix", "spotify", "steam", "cafe", "кафе", "coffee", "кава",
                    "restaurant", "ресторан", "mcdonald", "kfc", "starbucks", "pizza", "піца")

    def _rule_based_categorization(self, description: str) -> Optional[str]:
        """Fallback when the model is unavailable: a 50/30/20 bucket, or None if no rule matches."""
        text = description.lower()
        if any(word in text for word in self._WANTS_WORDS):
            return "WANTS"
        if any(word in text for word in self._NEEDS_WORDS):
            return "NEEDS"
        return None

    def _call_model_predict(self, description: str, amount: float) -> Optional[str]:
        prompt = f"""Аналізуй цю транзакцію:
Опис: {description}
Сума: {amount} UAH

Віднеси її до однієї групи правила 50/30/20:
NEEDS: продукти, комунальні, транспорт, здоров'я, житло
WANTS: кафе і ресторани, розваги, шопінг, хобі, подорожі
SAVINGS: заощадження, інвестиції

Поверни ТІЛЬКИ одне слово: NEEDS, WANTS або SAVINGS. Нічого більше."""

        if not self.client:
           return None

        response = self._generate(prompt, GenerationConfig(
                temperature=0.1, # Low temperature for more deterministic output
            ),
        )
        return response.text.strip()

    def predict_category(self, description: str, amount: float) -> Optional[str]:
        """Predict a transaction category (cached, rate limited, keyword fallback)."""
        # 1. Check Cache
        cache_key = f"cat_cache_{self._get_cache_key(description, amount)}"
        if self._redis_available:
            cached_result = self.redis_client.get(cache_key)
            if cached_result in ("NEEDS", "WANTS", "SAVINGS"):  # older entries held free-text names
                logger.debug("category_cache_hit")
                return cached_result

        # 2. Check API Key Validation
        if not self.client:
            return self._rule_based_categorization(description)

        # 3. Check Rate Limiter
        if not self._check_rate_limit():
            return self._rule_based_categorization(description)

        # 4. Ask the model
        try:
            logger.debug("ai_predict_category_call")
            answer = (self._call_model_predict(description, amount) or "").strip().upper()
            answer = re.sub(r"[^A-Z]", "", answer)   # "WANTS." / "`WANTS`" from a local model; a sentence still falls back
            if answer in ("NEEDS", "WANTS", "SAVINGS"):
                if self._redis_available:
                    self.redis_client.setex(cache_key, 30 * 24 * 60 * 60, answer)  # cache for 30 days
                return answer
            logger.warning("ai_unexpected_response_format", response=answer[:40])
            return self._rule_based_categorization(description)

        except Exception as e:
             logger.error("ai_predict_category_failed", error=str(e))
             return self._rule_based_categorization(description)


    def get_financial_advice(self, question: str, context: Optional[dict]) -> str:
        """Answer a financial question with optional budget context."""
        safe_to_spend = context.get("safe_to_spend_daily") if context else None
        remaining_wants = context.get("remaining_wants") if context else None
        currency = context.get("currency", "UAH") if context else "UAH"

        if not self.client:
            return self._rule_based_advice(safe_to_spend, currency)

        context_block = ""
        if safe_to_spend is not None:
            context_block = (
                f"\nUser's current budget context:\n"
                f"- Daily safe-to-spend: {safe_to_spend:.2f} {currency}\n"
                f"- Remaining monthly wants budget: {remaining_wants:.2f} {currency}"
            )

        prompt = (
            f"You are a personal financial advisor using the 50/30/20 rule. {tone_style(context.get('tone') if context else None)} "
            f"Answer the user's question concisely (2-3 sentences) and in the same language they used."
            f"{context_block}\n\nUser: {question}"
        )

        try:
            response = self._generate(prompt, GenerationConfig(temperature=0.7),
            )
            return response.text.strip()
        except Exception as e:
            logger.error("ai_financial_advice_failed", error=str(e))
            return self._rule_based_advice(safe_to_spend, currency)

    def _rule_based_advice(self, safe_to_spend: Optional[float], currency: str) -> str:
        if safe_to_spend is not None:
            return (
                f"Your daily safe-to-spend is {safe_to_spend:.2f} {currency}. "
                f"Stay within this limit to hit your monthly savings goal."
            )
        return (
            "Follow the 50/30/20 rule: allocate 50% of income to needs, "
            "30% to wants, and 20% to savings. Track every expense consistently."
        )

    def validate_purchase(self, amount: float, category: str, budget: float) -> bool:
        """Ask the model whether a purchase fits the budget."""
        if not self.client:
            # Fallback simple logic
            return amount <= budget

        prompt = f"""You are a financial advisor. 
The user wants to make a purchase of {amount} in the category '{category}'.
Their current remaining budget for this category is {budget}.
Should they make this purchase? Reply ONLY 'True' for yes, or 'False' for no."""

        try:
            response = self._generate(prompt, GenerationConfig(
                    temperature=0.1,
                ),
            )
            result = response.text.strip().lower()
            return 'true' in result
        except Exception as e:
            logger.error("ai_purchase_validation_failed", error=str(e))
            return amount <= budget

    # Plan chat

    def extract_plan_actions(self, message: str, plan: dict) -> dict:
        """Extract plan edits from a chat message as {"actions": [...]}."""
        if not self.client or not self._check_rate_limit():
            return {"actions": []}

        import json

        known = {
            "obligations": [o["name"] for o in plan.get("obligations", [])],
            "goals": [g["name"] for g in plan.get("goals", [])],
        }
        prompt = f"""Today is {today().isoformat()}. Currency: {plan.get('currency', 'UAH')}.
The user chats with a personal budget assistant. Extract ONLY changes the user explicitly
asks to make or states as fact. Do not invent amounts. Existing items: {json.dumps(known, ensure_ascii=False)}

Allowed actions (JSON objects):
- {{"type":"add_obligation","name":str,"amount":number}}   fixed monthly payment (rent, utilities, loan, subscription)
- {{"type":"remove_obligation","name":str}}
- {{"type":"add_goal","name":str,"target_amount":number,"deadline":"YYYY-MM-DD"|null,"saved_amount":number}}
- {{"type":"remove_goal","name":str}}
- {{"type":"contribute_goal","name":str,"amount":number}}   money the user just put aside
- {{"type":"set_income","amount":number}}   the user's monthly income / monthly budget total becomes this amount ("change my monthly budget from 10000 to 17000" -> amount 17000)
- {{"type":"log_cash_expense","description":str,"amount":number,"category":"NEEDS"|"WANTS"}}   something the user says they paid for in CASH
- {{"type":"log_income","description":str,"amount":number,"cash":bool}}   money the user says they just received ("parents gave me 500")

Questions ("can I buy...", "where can I save") need NO action. Reply with JSON: {{"actions":[...]}}

User message: {message}"""
        try:
            response = self._generate(prompt, GenerationConfig(
                    temperature=0.0, json=True
                ),
            )
            return json.loads(response.text)
        except Exception as e:
            logger.error("ai_plan_extract_failed", error=str(e))
            return {"actions": []}

    def narrate_plan(self, message: str, plan: dict, applied: list, rejected: list) -> Optional[str]:
        """One sentence of tone for the reply; dropped if it contains numbers."""
        if not self.client or not self._check_rate_limit():
            return None

        import json

        language = plan.get("language", "uk")
        samples = plan.get("style_samples") or []
        mirror = ""
        if plan.get("tone") == "BUDDY" and samples:
            mirror = (
                "\nHOW THIS USER WRITES (their recent messages, oldest first):\n"
                + "\n".join(f"- {s}" for s in samples)
                + "\nMirror their way of talking: similar vocabulary, slang, formality, punctuation, emoji and the "
                  "same language mix (including Russian-mixed speech if that is how they write). Do not copy their "
                  "sentences, never mock mistakes, mild slang only, no slurs and no insults aimed at them.\n"
            )
        conversation = plan.get("conversation") or []
        earlier = ""
        if conversation:
            earlier = "\nEARLIER IN THIS CONVERSATION (oldest first, for context only):\n" + "\n".join(
                f"{'User' if m['role'] == 'user' else 'You'}: {m['text']}" for m in conversation) + "\n"
        context = {
            "plan_status": plan["status"],
            "user_asked_to_buy_something": bool(plan.get("purchase_question")),
            "changes_applied": [a.get("type") for a in applied],
            "some_changes_rejected": bool(rejected),
        }
        prompt = f"""You are the voice of a personal budget app's advisor. {tone_style(plan.get("tone"))}
The app has ALREADY written the factual part of the reply: all numbers, the verdict on a purchase and the
confirmation of changes. Your job is only to add ONE short sentence (at most 25 words) in your style that reacts to
the user's message. Write in {"Ukrainian" if language == "uk" else "English"} (or the user's own mix, see below).
STRICT RULES: no digits, no amounts, no currency, no verdict on whether they can afford something, no promises, do
not repeat facts and never invent facts about the user. If the user is just chatting, answer naturally and briefly.
If they asked to buy something, react to the idea of the purchase without saying whether it fits the budget.

CONTEXT: {json.dumps(context)}
{mirror}{earlier}
User: {message}"""
        try:
            response = self._generate(prompt, GenerationConfig(temperature=0.8, max_tokens=90))
        except Exception as e:
            logger.error("ai_plan_narrate_failed", error=str(e))
            return None
        text = " ".join((response.text or "").split())
        has_cyrillic = bool(re.search(r"[А-Яа-яІіЇїЄєҐґ]", text))
        wrong_language = has_cyrillic != (language == "uk")   # Ukrainian expected but English came back, or vice versa
        if not text or len(text) > 300 or wrong_language or re.search(r"\d|₴|грн|uah|hrn", text, re.IGNORECASE):
            logger.warning("ai_narration_discarded", reason="empty, long, wrong language or contains figures")
            return None
        return text


class RulesOnlyAdvisor(LLMAdvisor):
    """AI_PROVIDER=none: no model at all, every answer comes from the deterministic fallbacks."""

    def __init__(self):
        self.client = None
        self.redis_client = None
        self._redis_available = False
        self._breaker = CircuitBreaker(BREAKER_COOLDOWN_SECONDS)
