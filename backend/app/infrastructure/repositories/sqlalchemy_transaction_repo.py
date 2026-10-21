from datetime import date, datetime, timezone
from typing import Optional

from sqlmodel import Session, select, func

from app.domain.interfaces.repositories import ITransactionRepository
from app.infrastructure.persistence.transaction_model import TransactionModel


class SQLAlchemyTransactionRepository(ITransactionRepository):
    """SQLAlchemy implementation of ITransactionRepository."""

    def __init__(self, session: Session):
        self.session = session

    def add(self, transaction: TransactionModel) -> TransactionModel:
        self.session.add(transaction)
        self.session.commit()
        self.session.refresh(transaction)
        return transaction

    def get_by_user(self, user_id: int) -> list[TransactionModel]:
        statement = (
            select(TransactionModel)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.deleted_at.is_(None))
            .order_by(TransactionModel.created_at.desc())
        )
        return list(self.session.exec(statement).all())

    def get_by_user_page(self, user_id: int, offset: int, limit: int) -> list[TransactionModel]:
        statement = (
            select(TransactionModel)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.deleted_at.is_(None))
            .order_by(TransactionModel.created_at.desc())
            .offset(offset)
            .limit(limit)
        )
        return list(self.session.exec(statement).all())

    def count_by_user(self, user_id: int) -> int:
        statement = (
            select(func.count())
            .select_from(TransactionModel)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.deleted_at.is_(None))
        )
        return self.session.exec(statement).one()

    def get_by_user_between(self, user_id: int, start: date, end: date) -> list[TransactionModel]:
        statement = (
            select(TransactionModel)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.deleted_at.is_(None))
            .where(TransactionModel.transaction_date >= start)
            .where(TransactionModel.transaction_date <= end)
            .order_by(TransactionModel.transaction_date.desc(), TransactionModel.created_at.desc())
        )
        return list(self.session.exec(statement).all())

    def get_by_id(self, transaction_id: int, user_id: int) -> Optional[TransactionModel]:
        statement = (
            select(TransactionModel)
            .where(TransactionModel.id == transaction_id)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.deleted_at.is_(None))
        )
        return self.session.exec(statement).first()

    def update(self, transaction: TransactionModel) -> TransactionModel:
        self.session.add(transaction)
        self.session.commit()
        self.session.refresh(transaction)
        return transaction

    def delete(self, transaction_id: int, user_id: int) -> bool:
        transaction = self.get_by_id(transaction_id, user_id)
        if not transaction:
            return False
        transaction.deleted_at = datetime.now(timezone.utc)
        self.session.add(transaction)
        self.session.commit()
        return True

    def get_by_mono_transaction_id(self, mono_id: str) -> Optional[TransactionModel]:
        """Find a non-deleted transaction by Monobank transaction ID."""
        statement = (
            select(TransactionModel)
            .where(TransactionModel.mono_transaction_id == mono_id)
            .where(TransactionModel.deleted_at.is_(None))
        )
        return self.session.exec(statement).first()
