import structlog
from typing import Callable, Optional

from app.domain.interfaces.repositories import IBudgetRepository, ITransactionRepository
from app.domain.interfaces.unit_of_work import IUnitOfWork
from app.domain.entities import Budget
from app.application.dto.budget_dto import CreateBudgetDTO, UpdateBudgetDTO
from app.application.use_cases.budget.create_budget import CreateBudgetUseCase
from app.application.use_cases.budget.calculate_safe_spend import CalculateSafeSpendUseCase
from app.application.use_cases.budget.apply_50_30_20_rule import apply_50_30_20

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

    def update_income(self, budget_id: int, user_id: int, dto: UpdateBudgetDTO) -> Optional[Budget]:
        budget = self.budget_repo.get_by_id(budget_id, user_id)
        if not budget:
            return None
        with self.uow.transaction():
            budget.reallocate(dto.monthly_income, *apply_50_30_20(dto.monthly_income))
            return self.budget_repo.update(budget)

    def get_safe_to_spend(self, user_id: int) -> Optional[dict]:
        return self._safe_spend_uc.execute(user_id)

    async def update_budget_calculations(self, user_id: int, amount: float, category: str) -> None:
        """Called by TransactionService after each transaction — no-op here, calculations are dynamic."""
        logger.debug("budget_recalc_triggered", user_id=user_id, category=category, amount=amount)
