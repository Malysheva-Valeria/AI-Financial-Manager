"""
Manual check against the real Gemini AI service (hits the live API if
GEMINI_API_KEY is set; otherwise exercises the fallback path).
Run: python scripts/manual/gemini_service_check.py
"""
import os
import sys
import logging

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', 'backend')))

logging.basicConfig(level=logging.DEBUG)

from app.infrastructure.external.gemini_ai_service import GeminiAIService

def run_checks():
    # If GEMINI_API_KEY is not set, we'll see fallbacks.
    # We can fake an API key if we want to see API initialization behavior,
    # but actual calls will fail unless it's a real key.

    # We'll test with whatever is in the env.
    service = GeminiAIService()

    print("\n--- Testing predict_category ---")
    cat1 = service.predict_category("Сільпо Київ", 450.0)
    print("Result 1:", cat1)

    cat2 = service.predict_category("Сільпо Київ", 450.0)
    print("Result 2 (Should be cached if Redis is available, or fallback if no key):", cat2)

    cat3 = service.predict_category("Movie ticket Multiplex", 200.0)
    print("Result 3:", cat3)

    print("\n--- Testing validate_purchase ---")
    is_valid = service.validate_purchase(450.0, "Продукти", 1000.0)
    print("Purchase within budget valid?", is_valid)

    is_invalid = service.validate_purchase(1500.0, "Розваги", 1000.0)
    print("Purchase over budget valid?", is_invalid)

if __name__ == "__main__":
    run_checks()
