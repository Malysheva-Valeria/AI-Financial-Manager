from typing import Optional

from sqlmodel import select

from app.domain.entities import User
from app.domain.interfaces.repositories import IUserRepository
from app.infrastructure.persistence.mappers import to_entity
from app.infrastructure.persistence.chat_message_model import ChatMessageModel
from app.infrastructure.persistence.password_reset_model import PasswordResetCodeModel
from app.infrastructure.persistence.refresh_token_model import RefreshTokenModel
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.repositories._base import SQLAlchemyRepository


class SQLAlchemyUserRepository(SQLAlchemyRepository, IUserRepository):
    def get_by_email(self, email: str) -> Optional[User]:
        """Find user by email (case-insensitive due to normalization)."""
        row = self.session.exec(select(UserModel).where(UserModel.email == email)).first()
        return to_entity(row, User) if row else None

    def get_by_id(self, user_id: int) -> Optional[User]:
        row = self.session.get(UserModel, user_id)
        return to_entity(row, User) if row else None

    def get_by_webhook_hash(self, webhook_hash: str) -> Optional[User]:
        """Find user by their unique Monobank webhook hash."""
        row = self.session.exec(select(UserModel).where(UserModel.webhook_hash == webhook_hash)).first()
        return to_entity(row, User) if row else None

    def add(self, user: User) -> User:
        return self._insert(user, UserModel)

    def update(self, user: User) -> User:
        return self._save(user, UserModel)

    def delete(self, user_id: int) -> None:
        """Permanently delete the user row. Transactions and budgets cascade via FK ondelete=CASCADE; the sessions,
        advisor history and reset codes are deleted explicitly as well, so they end even where foreign keys are not enforced (SQLite)."""
        row = self.session.get(UserModel, user_id)
        if row is not None:
            for model in (RefreshTokenModel, ChatMessageModel, PasswordResetCodeModel):
                for item in self.session.exec(select(model).where(model.user_id == user_id)):
                    self.session.delete(item)
            self.session.delete(row)
            self.session.flush()
