from typing import Optional

from sqlmodel import Session, select

from app.domain.interfaces.repositories import IPlanRepository
from app.infrastructure.persistence.plan_model import GoalModel, ObligationModel


class SQLAlchemyPlanRepository(IPlanRepository):
    def __init__(self, session: Session):
        self.session = session

    def list_obligations(self, user_id: int) -> list[ObligationModel]:
        stmt = select(ObligationModel).where(ObligationModel.user_id == user_id).order_by(ObligationModel.id)
        return list(self.session.exec(stmt).all())

    def add_obligation(self, obligation: ObligationModel) -> ObligationModel:
        self.session.add(obligation)
        self.session.commit()
        self.session.refresh(obligation)
        return obligation

    def delete_obligation(self, obligation_id: int, user_id: int) -> bool:
        stmt = select(ObligationModel).where(
            ObligationModel.id == obligation_id, ObligationModel.user_id == user_id
        )
        row = self.session.exec(stmt).first()
        if not row:
            return False
        self.session.delete(row)
        self.session.commit()
        return True

    def list_goals(self, user_id: int) -> list[GoalModel]:
        stmt = select(GoalModel).where(GoalModel.user_id == user_id).order_by(GoalModel.id)
        return list(self.session.exec(stmt).all())

    def get_goal(self, goal_id: int, user_id: int) -> Optional[GoalModel]:
        stmt = select(GoalModel).where(GoalModel.id == goal_id, GoalModel.user_id == user_id)
        return self.session.exec(stmt).first()

    def add_goal(self, goal: GoalModel) -> GoalModel:
        self.session.add(goal)
        self.session.commit()
        self.session.refresh(goal)
        return goal

    def update_goal(self, goal: GoalModel) -> GoalModel:
        self.session.add(goal)
        self.session.commit()
        self.session.refresh(goal)
        return goal

    def delete_goal(self, goal_id: int, user_id: int) -> bool:
        row = self.get_goal(goal_id, user_id)
        if not row:
            return False
        self.session.delete(row)
        self.session.commit()
        return True
