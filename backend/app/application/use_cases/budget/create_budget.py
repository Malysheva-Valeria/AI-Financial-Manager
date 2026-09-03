from decimal import Decimal
from datetime import date

from app.domain.interfaces.repositories import IBudgetRepository
from app.infrastructure.persistence.budget_model import BudgetModel
from app.application.use_cases.budget.apply_50_30_20_rule import apply_50_30_20


class CreateBudgetUseCase:
    def __init__(self, budget_repo: IBudgetRepository):
        self.budget_repo = budget_repo

    def execute(
        self,
        user_id: int,
        monthly_income: Decimal,
        currency: str,
        period_start_date: date,
        period_end_date: date,
    ) -> BudgetModel:
        needs, wants, savings = apply_50_30_20(monthly_income)

        budget = BudgetModel(
            user_id=user_id,
            currency=currency.upper(),
            monthly_income=monthly_income,
            needs_allocated=needs,
            wants_allocated=wants,
            savings_allocated=savings,
            period_start_date=period_start_date,
            period_end_date=period_end_date,
        )
        return self.budget_repo.add(budget)
