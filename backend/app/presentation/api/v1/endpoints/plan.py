from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Response, status

from app.application.services.plan_chat_service import PlanChatService
from app.application.services.plan_service import NoActiveBudget, PlanService
from app.domain.entities import User
from app.presentation.api.dependencies import get_current_user, get_plan_service, get_plan_chat_service
from app.presentation.api.v1.schemas.plan_schema import (
    ContributeRequest,
    GoalCreate,
    ObligationCreate,
    PlanChatRequest,
    PlanChatResponse,
    PlanResponse,
)

router = APIRouter()

_NO_BUDGET = "No active budget for today. Create one first."


def _require_budget(service: PlanService, user_id: int) -> None:
    """Check before writing so a 404 never follows a saved change."""
    if not service.has_budget(user_id):
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail=_NO_BUDGET)


def _plan_or_404(service: PlanService, user_id: int) -> dict:
    try:
        return service.get_plan(user_id)
    except NoActiveBudget:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail=_NO_BUDGET)


@router.get("/", response_model=PlanResponse)
def get_plan(
    current_user: User = Depends(get_current_user),
    service: PlanService = Depends(get_plan_service),
) -> Any:
    """Obligations, goals and the resulting daily allowance for the current month."""
    return _plan_or_404(service, current_user.id)


@router.post("/obligations", response_model=PlanResponse, status_code=status.HTTP_201_CREATED)
def add_obligation(
    body: ObligationCreate,
    current_user: User = Depends(get_current_user),
    service: PlanService = Depends(get_plan_service),
) -> Any:
    _require_budget(service, current_user.id)
    service.add_obligation(current_user.id, body.name, body.amount)
    return _plan_or_404(service, current_user.id)


@router.delete("/obligations/{obligation_id}", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
def delete_obligation(
    obligation_id: int,
    current_user: User = Depends(get_current_user),
    service: PlanService = Depends(get_plan_service),
) -> Response:
    if not service.remove_obligation(current_user.id, obligation_id):
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Obligation not found")
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/goals", response_model=PlanResponse, status_code=status.HTTP_201_CREATED)
def add_goal(
    body: GoalCreate,
    current_user: User = Depends(get_current_user),
    service: PlanService = Depends(get_plan_service),
) -> Any:
    _require_budget(service, current_user.id)
    try:
        service.add_goal(current_user.id, body.name, body.target_amount, body.deadline, body.saved_amount)
    except ValueError as exc:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, detail=str(exc))
    return _plan_or_404(service, current_user.id)


@router.post("/goals/{goal_id}/contribute", response_model=PlanResponse)
def contribute_to_goal(
    goal_id: int,
    body: ContributeRequest,
    current_user: User = Depends(get_current_user),
    service: PlanService = Depends(get_plan_service),
) -> Any:
    _require_budget(service, current_user.id)
    if service.contribute(current_user.id, goal_id, body.amount) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Goal not found")
    return _plan_or_404(service, current_user.id)


@router.delete("/goals/{goal_id}", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
def delete_goal(
    goal_id: int,
    current_user: User = Depends(get_current_user),
    service: PlanService = Depends(get_plan_service),
) -> Response:
    if not service.remove_goal(current_user.id, goal_id):
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="Goal not found")
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/chat", response_model=PlanChatResponse)
def plan_chat(
    body: PlanChatRequest,
    current_user: User = Depends(get_current_user),
    service: PlanChatService = Depends(get_plan_chat_service),
) -> Any:
    """Budget coach chat: applies the requested plan edits and replies."""
    try:
        return service.chat(current_user.id, body.message, current_user.advisor_tone)
    except NoActiveBudget:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail=_NO_BUDGET)
