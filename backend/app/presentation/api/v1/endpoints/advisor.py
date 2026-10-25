from fastapi import APIRouter, Depends, HTTPException, status

from app.domain.entities import User
from app.application.services.advisor_service import AdvisorService
from app.presentation.api.dependencies import get_current_user, get_advisor_service
from app.presentation.api.v1.schemas.advisor_schema import (
    AdviceRequest,
    AdviceResponse,
    ValidatePurchaseRequest,
    ValidatePurchaseResponse,
)

router = APIRouter()


@router.post("/advice", response_model=AdviceResponse)
def get_advice(
    body: AdviceRequest,
    current_user: User = Depends(get_current_user),
    service: AdvisorService = Depends(get_advisor_service),
) -> AdviceResponse:
    """Get AI financial advice for a user question, enriched with budget context."""
    result = service.get_advice(current_user.id, body.question, current_user.advisor_tone)
    return AdviceResponse(**result)


@router.post("/validate-purchase", response_model=ValidatePurchaseResponse)
def validate_purchase(
    body: ValidatePurchaseRequest,
    current_user: User = Depends(get_current_user),
    service: AdvisorService = Depends(get_advisor_service),
) -> ValidatePurchaseResponse:
    """Check whether a planned purchase fits the remaining WANTS budget."""
    result = service.validate_purchase(current_user.id, body.amount, current_user.advisor_tone, body.language)
    if result is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No active budget for today. Create one first.",
        )
    return ValidatePurchaseResponse(**result)
