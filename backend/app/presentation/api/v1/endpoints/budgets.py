from typing import Any

from fastapi import APIRouter, Depends, HTTPException, status

from app.application.dto.budget_dto import CreateBudgetDTO, UpdateBudgetDTO
from app.domain.entities import User
from app.domain.errors import DomainValidationError
from app.application.services.budget_service import BudgetService
from app.presentation.api.dependencies import get_current_user, get_budget_service
from app.presentation.api.v1.schemas.budget_schema import (
    BudgetCreate,
    BudgetUpdate,
    BudgetResponse,
    SafeToSpendResponse,
)

router = APIRouter()


@router.post("/", response_model=BudgetResponse, status_code=status.HTTP_201_CREATED)
def create_budget(
    body: BudgetCreate,
    current_user: User = Depends(get_current_user),
    service: BudgetService = Depends(get_budget_service),
) -> Any:
    """
    Create a monthly budget.
    50/30/20 allocations are calculated automatically from monthly_income.
    Only one budget per period per user (unique constraint on DB level).
    """
    try:
        return BudgetResponse.from_entity(service.create_budget(
            user_id=current_user.id,
            dto=CreateBudgetDTO(
                monthly_income=body.monthly_income,
                currency=body.currency,
                period_start_date=body.period_start_date,
                period_end_date=body.period_end_date,
            ),
        ))
    except DomainValidationError:
        raise  # a 422 from the global handler, not a conflict
    except Exception as exc:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=str(exc))


@router.get("/", response_model=list[BudgetResponse])
def list_budgets(
    current_user: User = Depends(get_current_user),
    service: BudgetService = Depends(get_budget_service),
) -> Any:
    """All of the user's budgets, most recent period first (history)."""
    return [BudgetResponse.from_entity(b) for b in service.list_budgets(current_user.id)]


@router.get("/current", response_model=BudgetResponse)
def get_current_budget(
    current_user: User = Depends(get_current_user),
    service: BudgetService = Depends(get_budget_service),
) -> Any:
    """Get the budget whose period covers today."""
    budget = service.get_current_budget(current_user.id)
    if not budget:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No active budget for today. Create one first.",
        )
    return BudgetResponse.from_entity(budget)


@router.get("/safe-to-spend", response_model=SafeToSpendResponse)
def get_safe_to_spend(
    current_user: User = Depends(get_current_user),
    service: BudgetService = Depends(get_budget_service),
) -> Any:
    """
    Calculate how much money is safe to spend today.
    Based on remaining WANTS budget divided by days left in the month.
    """
    result = service.get_safe_to_spend(current_user.id)
    if not result:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No active budget for today. Create one first.",
        )
    return result


@router.get("/{budget_id}", response_model=BudgetResponse)
def get_budget(
    budget_id: int,
    current_user: User = Depends(get_current_user),
    service: BudgetService = Depends(get_budget_service),
) -> Any:
    """Get a specific budget by ID."""
    budget = service.get_budget_by_id(budget_id, current_user.id)
    if not budget:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Budget not found")
    return BudgetResponse.from_entity(budget)


@router.patch("/{budget_id}", response_model=BudgetResponse)
def update_budget(
    budget_id: int,
    body: BudgetUpdate,
    current_user: User = Depends(get_current_user),
    service: BudgetService = Depends(get_budget_service),
) -> Any:
    """Update monthly income — 50/30/20 allocations are recalculated automatically."""
    budget = service.update_income(budget_id, current_user.id, UpdateBudgetDTO(monthly_income=body.monthly_income))
    if not budget:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Budget not found")
    return BudgetResponse.from_entity(budget)
