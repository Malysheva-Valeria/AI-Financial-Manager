from typing import Optional

from sqlalchemy import delete
from sqlmodel import select

from app.domain.entities import PasswordResetCode
from app.domain.interfaces.repositories import IPasswordResetRepository
from app.infrastructure.persistence.mappers import to_entity
from app.infrastructure.persistence.password_reset_model import PasswordResetCodeModel
from app.infrastructure.repositories._base import SQLAlchemyRepository


class SQLAlchemyPasswordResetRepository(SQLAlchemyRepository, IPasswordResetRepository):
    def add(self, code: PasswordResetCode) -> PasswordResetCode:
        return self._insert(code, PasswordResetCodeModel)

    def latest(self, user_id: int) -> Optional[PasswordResetCode]:
        row = self.session.exec(
            select(PasswordResetCodeModel)
            .where(PasswordResetCodeModel.user_id == user_id)
            .order_by(PasswordResetCodeModel.id.desc())
        ).first()
        return to_entity(row, PasswordResetCode) if row else None

    def update(self, code: PasswordResetCode) -> PasswordResetCode:
        return self._save(code, PasswordResetCodeModel)

    def delete_for_user(self, user_id: int) -> None:
        self.session.execute(delete(PasswordResetCodeModel).where(PasswordResetCodeModel.user_id == user_id))
        self.session.flush()
