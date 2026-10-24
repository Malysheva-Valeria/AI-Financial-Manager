from typing import Optional

from sqlmodel import select

from app.domain.entities import Goal, Obligation
from app.domain.interfaces.repositories import IPlanRepository
from app.infrastructure.persistence.mappers import to_entity
from app.infrastructure.persistence.plan_model import GoalModel, ObligationModel
from app.infrastructure.repositories._base import SQLAlchemyRepository


class SQLAlchemyPlanRepository(SQLAlchemyRepository, IPlanRepository):
    def list_obligations(self, user_id: int) -> list[Obligation]:
        stmt = select(ObligationModel).where(ObligationModel.user_id == user_id).order_by(ObligationModel.id)
        return [to_entity(r, Obligation) for r in self.session.exec(stmt).all()]

    def add_obligation(self, obligation: Obligation) -> Obligation:
        return self._insert(obligation, ObligationModel)

    def delete_obligation(self, obligation_id: int, user_id: int) -> bool:
        stmt = select(ObligationModel).where(
            ObligationModel.id == obligation_id, ObligationModel.user_id == user_id
        )
        row = self.session.exec(stmt).first()
        if not row:
            return False
        self.session.delete(row)
        self.session.flush()
        return True

    def list_goals(self, user_id: int) -> list[Goal]:
        stmt = select(GoalModel).where(GoalModel.user_id == user_id).order_by(GoalModel.id)
        return [to_entity(r, Goal) for r in self.session.exec(stmt).all()]

    def _get_goal_row(self, goal_id: int, user_id: int) -> Optional[GoalModel]:
        stmt = select(GoalModel).where(GoalModel.id == goal_id, GoalModel.user_id == user_id)
        return self.session.exec(stmt).first()

    def get_goal(self, goal_id: int, user_id: int) -> Optional[Goal]:
        row = self._get_goal_row(goal_id, user_id)
        return to_entity(row, Goal) if row else None

    def add_goal(self, goal: Goal) -> Goal:
        return self._insert(goal, GoalModel)

    def update_goal(self, goal: Goal) -> Goal:
        return self._save(goal, GoalModel)

    def delete_goal(self, goal_id: int, user_id: int) -> bool:
        row = self._get_goal_row(goal_id, user_id)
        if not row:
            return False
        self.session.delete(row)
        self.session.flush()
        return True
