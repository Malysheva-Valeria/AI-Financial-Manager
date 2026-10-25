from typing import Optional

from sqlmodel import select

from app.domain.entities import Budget
from app.domain.interfaces.repositories import IBudgetRepository
from app.infrastructure.persistence.budget_model import BudgetModel
from app.infrastructure.persistence.mappers import to_entity
from app.infrastructure.repositories._base import SQLAlchemyRepository
from app.shared.helpers import today as local_today


class SQLAlchemyBudgetRepository(SQLAlchemyRepository, IBudgetRepository):
    def add(self, budget: Budget) -> Budget:
        return self._insert(budget, BudgetModel)

    def get_current(self, user_id: int) -> Optional[Budget]:
        today = local_today()
        statement = (
            select(BudgetModel)
            .where(BudgetModel.user_id == user_id)
            .where(BudgetModel.period_start_date <= today)
            .where(BudgetModel.period_end_date >= today)
            .order_by(BudgetModel.period_start_date.desc())
        )
        row = self.session.exec(statement).first()
        return to_entity(row, Budget) if row else None

    def list_by_user(self, user_id: int) -> list[Budget]:
        statement = (
            select(BudgetModel)
            .where(BudgetModel.user_id == user_id)
            .order_by(BudgetModel.period_start_date.desc())
        )
        return [to_entity(r, Budget) for r in self.session.exec(statement).all()]

    def get_by_id(self, budget_id: int, user_id: int) -> Optional[Budget]:
        statement = (
            select(BudgetModel)
            .where(BudgetModel.id == budget_id)
            .where(BudgetModel.user_id == user_id)
        )
        row = self.session.exec(statement).first()
        return to_entity(row, Budget) if row else None

    def update(self, budget: Budget) -> Budget:
        return self._save(budget, BudgetModel)
