from typing import Optional
from sqlmodel import Session, select
from app.domain.interfaces.repositories import IUserRepository
from app.infrastructure.persistence.user_model import UserModel

class SQLAlchemyUserRepository(IUserRepository):
    """
    SQLAlchemy implementation of User Repository.
    """
    
    def __init__(self, session: Session):
        self.session = session
        
    def get_by_email(self, email: str) -> Optional[UserModel]:
        """
        Find user by email (case-insensitive due to normalization).
        Returns None if user not found.
        """
        statement = select(UserModel).where(UserModel.email == email)
        result = self.session.exec(statement)
        return result.first()

    def get_by_webhook_hash(self, webhook_hash: str) -> Optional[UserModel]:
        """Find user by their unique Monobank webhook hash."""
        statement = select(UserModel).where(UserModel.webhook_hash == webhook_hash)
        return self.session.exec(statement).first()

    def add(self, user: UserModel) -> UserModel:
        """Add new user to database and commit."""
        self.session.add(user)
        self.session.commit()
        self.session.refresh(user)
        return user

    def update(self, user: UserModel) -> UserModel:
        self.session.add(user)
        self.session.commit()
        self.session.refresh(user)
        return user

    def delete(self, user_id: int) -> None:
        """Permanently delete the user row. Transactions and budgets cascade via FK ondelete=CASCADE."""
        user = self.session.get(UserModel, user_id)
        if user is not None:
            self.session.delete(user)
            self.session.commit()
