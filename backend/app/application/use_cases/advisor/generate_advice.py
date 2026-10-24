from typing import Optional

from app.domain.interfaces.ai_service import IAIAdvisor


class GenerateAdviceUseCase:
    """Answer a free-form money question using the user's safe-to-spend snapshot as context."""

    def __init__(self, ai_service: IAIAdvisor):
        self.ai_service = ai_service

    def execute(self, question: str, safe_to_spend: Optional[dict]) -> dict:
        advice = self.ai_service.get_financial_advice(question, safe_to_spend)
        return {
            "advice": advice,
            "safe_to_spend_daily": safe_to_spend["safe_to_spend_daily"] if safe_to_spend else None,
            "currency": safe_to_spend["currency"] if safe_to_spend else "UAH",
        }
