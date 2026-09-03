from pydantic import BaseModel, Field
from typing import Optional


class AdviceRequest(BaseModel):
    """iOS AdvisorEndpoint.getAdvice — POST /advisor/advice"""
    question: str = Field(..., min_length=1, max_length=500)


class AdviceResponse(BaseModel):
    """Returned to iOS GetAIAdviceUseCase."""
    advice: str
    safe_to_spend_daily: Optional[float] = None
    currency: str = "UAH"
