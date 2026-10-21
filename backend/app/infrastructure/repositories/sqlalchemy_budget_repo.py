from datetime import date
from typing import Optional

from sqlmodel import Session, select

from app.domain.interfaces.repositories import IBudgetRepository
from app.infrastructure.persistence.budget_model import BudgetModel


class SQLAlchemyBudgetRepository(IBudgetRepository):
    """SQLAlchemy implementation of IBudgetRepository."""

    def __init__(self, session: Session):
        self.session = session

    def add(self, budget: BudgetModel) -> BudgetModel:
        self.session.add(budget)
        self.session.commit()
        self.session.refresh(budget)
        return budget

    def get_current(self, user_id: int) -> Optional[BudgetModel]:
        today = date.today()
        statement = (
            select(BudgetModel)
            .where(BudgetModel.user_id == user_id)
            .where(BudgetModel.period_start_date <= today)
            .where(BudgetModel.period_end_date >= today)
            .order_by(BudgetModel.period_start_date.desc())
        )
        return self.session.exec(statement).first()

    def list_by_user(self, user_id: int) -> list[BudgetModel]:
        statement = (
            select(BudgetModel)
            .where(BudgetModel.user_id == user_id)
            .order_by(BudgetModel.period_start_date.desc())
        )
        return list(self.session.exec(statement).all())

    def get_by_id(self, budget_id: int, user_id: int) -> Optional[BudgetModel]:
        statement = (
            select(BudgetModel)
            .where(BudgetModel.id == budget_id)
            .where(BudgetModel.user_id == user_id)
        )
        return self.session.exec(statement).first()

    def update(self, budget: BudgetModel) -> BudgetModel:
        self.session.add(budget)
        self.session.commit()
        self.session.refresh(budget)
        return budget
