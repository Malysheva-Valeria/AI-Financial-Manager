from decimal import Decimal
from typing import Literal, Optional

from pydantic import BaseModel, Field


class AdviceRequest(BaseModel):
    """iOS AdvisorEndpoint.getAdvice — POST /advisor/advice"""
    question: str = Field(..., min_length=1, max_length=500)


class AdviceResponse(BaseModel):
    """Returned to iOS GetAIAdviceUseCase."""
    advice: str
    safe_to_spend_daily: Optional[float] = None
    currency: str = "UAH"


class ValidatePurchaseRequest(BaseModel):
    """POST /advisor/validate-purchase"""
    amount: Decimal = Field(..., gt=0, max_digits=10, decimal_places=2)
    description: Optional[str] = Field(None, max_length=255)


class ValidatePurchaseResponse(BaseModel):
    verdict: Literal["OK", "CAUTION", "NOT_RECOMMENDED"]
    amount: float
    currency: str
    remaining_wants_before: float
    remaining_wants_after: float
    safe_to_spend_daily_before: float
    safe_to_spend_daily_after: float
    days_left: int
