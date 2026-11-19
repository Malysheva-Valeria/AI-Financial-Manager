from datetime import date
from decimal import Decimal
from typing import Optional

from pydantic import BaseModel, Field


class ObligationCreate(BaseModel):
    name: str = Field(..., min_length=1, max_length=100)
    amount: Decimal = Field(..., gt=0, allow_inf_nan=False, max_digits=10, decimal_places=2)


class GoalCreate(BaseModel):
    name: str = Field(..., min_length=1, max_length=100)
    target_amount: Decimal = Field(..., gt=0, allow_inf_nan=False, max_digits=12, decimal_places=2)
    saved_amount: Decimal = Field(default=Decimal("0"), ge=0, allow_inf_nan=False, max_digits=12, decimal_places=2)
    deadline: Optional[date] = None


class ContributeRequest(BaseModel):
    amount: Decimal = Field(..., gt=0, allow_inf_nan=False, max_digits=12, decimal_places=2)


class ObligationItem(BaseModel):
    id: int
    name: str
    amount: float


class CashSummary(BaseModel):
    withdrawn_this_period: float
    logged_this_period: float
    unlogged_this_period: float
    on_hand: float


class GoalForecast(BaseModel):
    planned_date: Optional[str] = None
    realistic_date: Optional[str] = None
    months_needed: Optional[float] = None
    on_pace: Optional[bool] = None


class HistorySummary(BaseModel):
    months_analyzed: int
    avg_monthly_income: float
    avg_monthly_expense: float
    avg_monthly_surplus: float


class SuggestedObligation(BaseModel):
    name: str
    amount: float
    months_seen: int


class GoalItem(BaseModel):
    id: int
    name: str
    target_amount: float
    saved_amount: float
    remaining: float
    deadline: Optional[str] = None
    monthly_contribution: float
    requested_monthly: float
    feasible: bool
    achievable_by: Optional[str] = None
    progress: float
    forecast: GoalForecast


class TopExpense(BaseModel):
    description: str
    total: float
    count: int


class PlanResponse(BaseModel):
    currency: str
    period_start: str
    period_end: str
    days_left: int
    income: float
    obligations: list[ObligationItem]
    obligations_total: float
    goals: list[GoalItem]
    goals_monthly_total: float
    daily_pool: float
    spent_flexible: float
    remaining_pool: float
    daily_allowance: float
    status: str
    top_expenses: list[TopExpense]
    history: Optional[HistorySummary] = None
    cash: Optional[CashSummary] = None
    suggested_obligations: list[SuggestedObligation] = []


class PlanChatRequest(BaseModel):
    message: str = Field(..., min_length=1, max_length=1000)


class PlanChatResponse(BaseModel):
    reply: str
    applied: list[dict]
    plan: PlanResponse
