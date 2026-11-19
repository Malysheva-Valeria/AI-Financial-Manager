import structlog
from typing import Callable, Optional

from app.domain.interfaces.repositories import IBudgetRepository, ITransactionRepository
from app.domain.interfaces.unit_of_work import IUnitOfWork
from app.domain.entities import Budget
from app.application.dto.budget_dto import CreateBudgetDTO, UpdateBudgetDTO
from app.application.use_cases.budget.create_budget import CreateBudgetUseCase
from app.application.use_cases.budget.calculate_safe_spend import CalculateSafeSpendUseCase
from app.application.use_cases.budget.follow_income import follow_income

logger = structlog.get_logger()


class BudgetService:
    """Orchestrates budget use cases."""

    def __init__(
        self,
        budget_repo: IBudgetRepository,
        transaction_repo: ITransactionRepository,
        *,
        uow: IUnitOfWork,
        get_plan: Callable[[int], Optional[dict]],
    ):
        self.uow = uow
        self.budget_repo = budget_repo
        self.transaction_repo = transaction_repo
        self._create_uc = CreateBudgetUseCase(budget_repo)
        self._safe_spend_uc = CalculateSafeSpendUseCase(get_plan)

    def create_budget(self, user_id: int, dto: CreateBudgetDTO) -> Budget:
        with self.uow.transaction():
            return self._create_uc.execute(user_id, dto)

    def get_current_budget(self, user_id: int) -> Optional[Budget]:
        return self.budget_repo.get_current(user_id)

    def list_budgets(self, user_id: int) -> list[Budget]:
        return self.budget_repo.list_by_user(user_id)

    def get_budget_by_id(self, budget_id: int, user_id: int) -> Optional[Budget]:
        return self.budget_repo.get_by_id(budget_id, user_id)

    def update_budget(self, budget_id: int, user_id: int, dto: UpdateBudgetDTO) -> Optional[Budget]:
        """Update income and/or category limits; custom limits must sum to the income."""
        budget = self.budget_repo.get_by_id(budget_id, user_id)
        if not budget:
            return None
        income = dto.monthly_income if dto.monthly_income is not None else budget.monthly_income
        if dto.needs is not None:
            needs, wants, savings = dto.needs, dto.wants, dto.savings
        else:
            needs, wants, savings = self._follow_income(budget, income)
        with self.uow.transaction():
            budget.reallocate(income, needs, wants, savings)
            return self.budget_repo.update(budget)

    @staticmethod
    def _follow_income(budget: Budget, income):
        return follow_income(budget, income)

    def get_safe_to_spend(self, user_id: int) -> Optional[dict]:
        return self._safe_spend_uc.execute(user_id)
