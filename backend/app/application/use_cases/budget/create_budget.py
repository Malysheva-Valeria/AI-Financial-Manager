from app.application.dto.budget_dto import CreateBudgetDTO
from app.domain.interfaces.repositories import IBudgetRepository
from app.domain.entities import Budget
from app.domain.errors import ConflictError, DomainValidationError
from app.application.use_cases.budget.apply_50_30_20_rule import apply_50_30_20


MAX_PERIOD_DAYS = 31   # a budget is monthly: the longest month


class CreateBudgetUseCase:
    def __init__(self, budget_repo: IBudgetRepository):
        self.budget_repo = budget_repo

    def execute(self, user_id: int, dto: CreateBudgetDTO) -> Budget:
        """Raises DomainValidationError (422) for a period longer than a month and ConflictError (409) when the
        period overlaps another budget of the user (the current budget would silently hide part of the spending)."""
        start, end = dto.period_start_date, dto.period_end_date
        if end >= start and (end - start).days + 1 > MAX_PERIOD_DAYS:
            raise DomainValidationError(f"A budget period must not be longer than {MAX_PERIOD_DAYS} days")
        for other in self.budget_repo.list_by_user(user_id):
            if other.period_start_date <= end and start <= other.period_end_date:
                raise ConflictError(
                    f"A budget for {other.period_start_date.isoformat()} – {other.period_end_date.isoformat()} "
                    "already covers part of this period"
                )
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
