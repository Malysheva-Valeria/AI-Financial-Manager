from app.application.dto.budget_dto import CreateBudgetDTO
from app.domain.interfaces.repositories import IBudgetRepository
from app.domain.entities import Budget
from app.application.use_cases.budget.apply_50_30_20_rule import apply_50_30_20


class CreateBudgetUseCase:
    def __init__(self, budget_repo: IBudgetRepository):
        self.budget_repo = budget_repo

    def execute(self, user_id: int, dto: CreateBudgetDTO) -> Budget:
        needs, wants, savings = apply_50_30_20(dto.monthly_income)

        budget = Budget(
            user_id=user_id,
            currency=dto.currency.upper(),
            monthly_income=dto.monthly_income,
            needs_allocated=needs,
            wants_allocated=wants,
            savings_allocated=savings,
            period_start_date=dto.period_start_date,
            period_end_date=dto.period_end_date,
        )
        return self.budget_repo.add(budget)
