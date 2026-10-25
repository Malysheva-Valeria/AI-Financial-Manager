import os
import hashlib
import structlog
from typing import Optional

from google import genai
from google.genai import types
import redis

from app.core.config import settings
from app.domain.interfaces.ai_service import IAIAdvisor
from app.infrastructure.external.circuit_breaker import CircuitBreaker
from app.shared.helpers import today

logger = structlog.get_logger()

# A chat turn makes two model calls and the user is waiting: fail fast and use the rule-based fallbacks.
REQUEST_TIMEOUT_MS = 12000  # the SDK rejects deadlines under 10 s
BREAKER_COOLDOWN_SECONDS = 60.0


TONE_STYLES = {
    "ACCOUNTANT": "Style: a calm, precise accountant. Address the user formally (Ви / you), dry and factual, no jokes.",
    "BUDDY": ("Style: a close friend who is good with money. Address the user informally (ти / you), casual and "
              "teasing; you may playfully roast a wasteful purchase (\"Ти серйозно? За 180 грн каву?\"), "
              "but no slurs, no real insults, and the verdict itself must stay honest and based on the numbers."),
}


def tone_style(tone: Optional[str]) -> str:
    return TONE_STYLES.get((tone or "ACCOUNTANT").upper(), TONE_STYLES["ACCOUNTANT"])


class AIUnavailableError(Exception):
    """The model was failing a moment ago; callers fall back without waiting for it again."""


class GeminiAIService(IAIAdvisor):
    """
    AI Service implementation using Google Gemini API.
    Provides response caching and rate limiting via Redis.
    """
    
    def __init__(self):
        # Initialize Gemini Client
        api_key = os.environ.get("GOOGLE_API_KEY", "")
        if not api_key:
            logger.warning("gemini_api_key_missing")
            self.client = None
        else:
            # No SDK-level retries: a 503 is answered by the fallback, not by making the user wait.
            self.client = genai.Client(
                api_key=api_key,
                http_options=types.HttpOptions(
                    timeout=REQUEST_TIMEOUT_MS,
                    retry_options=types.HttpRetryOptions(attempts=1),
                ),
            )
            
        # Initialize Redis for caching and rate limiting
        try:
            self.redis_client = redis.Redis(
                host=settings.redis_host, port=settings.redis_port, db=0, decode_responses=True,
                socket_connect_timeout=0.2, socket_timeout=0.5,
            )
            self.redis_client.ping()
            self._redis_available = True
        except redis.RedisError as e:
            logger.warning("redis_unavailable", error=str(e))
            self._redis_available = False
            self.redis_client = None

        self.model_name = 'gemini-2.5-flash'
        self._breaker = CircuitBreaker(BREAKER_COOLDOWN_SECONDS)
        self.rate_limit_token_bucket_key = "gemini_rate_limit"
        self.max_requests_per_minute = 10  # Arbitrary limit

    @property
    def is_available(self) -> bool:
        return self.client is not None and not self._breaker.is_open

    def _generate(self, prompt: str, config: types.GenerateContentConfig):
        """The only place that talks to the model: one attempt, a timeout, and a cooldown after a failure."""
        if self._breaker.is_open:
            raise AIUnavailableError("Gemini cooling down after a failure")
        try:
            response = self.client.models.generate_content(
                model=self.model_name, contents=prompt, config=config
            )
        except Exception:
            self._breaker.record_failure()
            raise
        self._breaker.record_success()
        return response

    def _check_rate_limit(self) -> bool:
        """
        Simple Redis-based token bucket / counter.
        Returns True if allowed, False if limit exceeded.
        """
        if not self._redis_available:
            return True # If no Redis, ignore rate limiting
            
        current_count = self.redis_client.incr(self.rate_limit_token_bucket_key)
        if current_count == 1:
            self.redis_client.expire(self.rate_limit_token_bucket_key, 60) # Reset every minute
            
        if current_count > self.max_requests_per_minute:
            logger.warning("gemini_rate_limit_exceeded")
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

    def _call_gemini_predict(self, description: str, amount: float) -> Optional[str]:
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

        response = self._generate(prompt, types.GenerateContentConfig(
                temperature=0.1, # Low temperature for more deterministic output
            ),
        )
        return response.text.strip()

    def predict_category(self, description: str, amount: float) -> Optional[str]:
        """
        Predict the category of a transaction.
        Cached, rate limited, one model attempt; falls back to keyword rules.
        """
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
            logger.debug("gemini_predict_category_call")
            answer = (self._call_gemini_predict(description, amount) or "").strip().upper()
            if answer in ("NEEDS", "WANTS", "SAVINGS"):
                if self._redis_available:
                    self.redis_client.setex(cache_key, 30 * 24 * 60 * 60, answer)  # cache for 30 days
                return answer
            logger.warning("gemini_unexpected_response_format", response=answer[:40])
            return self._rule_based_categorization(description)

        except Exception as e:
             logger.error("gemini_predict_category_failed", error=str(e))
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
            response = self._generate(prompt, types.GenerateContentConfig(temperature=0.7),
            )
            return response.text.strip()
        except Exception as e:
            logger.error("gemini_financial_advice_failed", error=str(e))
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
        """
        Validate if a purchase logic aligns with the user's budget and goals using AI.
        """
        if not self.client:
            # Fallback simple logic
            return amount <= budget

        prompt = f"""You are a financial advisor. 
The user wants to make a purchase of {amount} in the category '{category}'.
Their current remaining budget for this category is {budget}.
Should they make this purchase? Reply ONLY 'True' for yes, or 'False' for no."""

        try:
            response = self._generate(prompt, types.GenerateContentConfig(
                    temperature=0.1,
                ),
            )
            result = response.text.strip().lower()
            return 'true' in result
        except Exception as e:
            logger.error("gemini_purchase_validation_failed", error=str(e))
            return amount <= budget

    # ------------------------------------------------------------------
    # Personal plan conversation
    # ------------------------------------------------------------------

    def extract_plan_actions(self, message: str, plan: dict) -> dict:
        """
        Turn a chat message into structured plan edits. Returns {"actions": [...]}.
        The model only *edits inputs* (obligations/goals); it never computes the budget.
        Without an API key no edits are extracted.
        """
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
- {{"type":"log_cash_expense","description":str,"amount":number,"category":"NEEDS"|"WANTS"}}   something the user says they paid for in CASH

Questions ("can I buy...", "where can I save") need NO action. Reply with JSON: {{"actions":[...]}}

User message: {message}"""
        try:
            response = self._generate(prompt, types.GenerateContentConfig(
                    temperature=0.0, response_mime_type="application/json"
                ),
            )
            return json.loads(response.text)
        except Exception as e:
            logger.error("gemini_plan_extract_failed", error=str(e))
            return {"actions": []}

    def narrate_plan(self, message: str, plan: dict, applied: list, rejected: list) -> Optional[str]:
        """Write the assistant's reply from the already-computed plan. None -> caller falls back."""
        if not self.client or not self._check_rate_limit():
            return None

        import json

        facts = {
            "currency": plan["currency"],
            "income": plan["income"],
            "obligations": plan["obligations"],
            "goals": plan["goals"],
            "daily_allowance": plan["daily_allowance"],
            "remaining_pool_this_month": plan["remaining_pool"],
            "days_left": plan["days_left"],
            "status": plan["status"],
            "biggest_everyday_expenses": plan["top_expenses"],
            "bank_history_avg_per_month": plan.get("history"),
            "cash": plan.get("cash"),
            "possible_untracked_obligations": plan.get("suggested_obligations"),
            "changes_just_applied": applied,
            "changes_rejected": rejected,
        }
        prompt = f"""You are a practical personal budget coach. {tone_style(plan.get("tone"))} Fixed obligations (rent, utilities) are
already reserved; the rest of the money is discussed with the user: goals (e.g. a vacation),
what to buy, where to save. Use ONLY the numbers in FACTS — never compute or invent new figures.
Answer in the user's language, in 3-5 short sentences. Write money as in FACTS with a space as thousands
separator, a comma before kopecks and the ₴ sign (e.g. 3 509,71 ₴, 24 568 ₴), never as 24568.0 UAH. Be concrete: how much per day they can spend
while saving, how much to set aside and when, which purchases to skip or delay, where to cut
(use biggest_everyday_expenses). If a goal is not feasible, say so and offer the achievable date
or a smaller target. Each goal has forecast.realistic_date (when the user will
actually reach it at their real saving pace from bank data) and forecast.on_pace — tell them when they will
accumulate the sum and whether that meets the deadline. Bank data does not show cash purchases: if cash.unlogged_this_period is large, ask what the
withdrawn cash was spent on (user can answer in chat and it will be recorded), and mention cash.on_hand as money in the wallet
that counts toward the daily budget. If possible_untracked_obligations is non-empty, offer to add them. If changes were applied, confirm them first. If the user needs information
you don't have (e.g. a goal's deadline or amount), ask one short question.

FACTS: {json.dumps(facts, ensure_ascii=False)}

User: {message}"""
        try:
            response = self._generate(prompt, types.GenerateContentConfig(temperature=0.6),
            )
            return response.text.strip()
        except Exception as e:
            logger.error("gemini_plan_narrate_failed", error=str(e))
            return None
