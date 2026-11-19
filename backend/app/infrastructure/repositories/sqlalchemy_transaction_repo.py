from datetime import date, datetime, timezone
from typing import Optional

from sqlmodel import func, select

from app.domain.entities import Transaction
from app.domain.value_objects.budget_category import BudgetCategory
from app.domain.interfaces.repositories import ITransactionRepository
from app.infrastructure.persistence.mappers import to_entity
from app.infrastructure.persistence.transaction_model import TransactionModel
from app.infrastructure.repositories._base import SQLAlchemyRepository


class SQLAlchemyTransactionRepository(SQLAlchemyRepository, ITransactionRepository):
    def add(self, transaction: Transaction) -> Transaction:
        return self._insert(transaction, TransactionModel)

    def _list(self, statement) -> list[Transaction]:
        return [to_entity(r, Transaction) for r in self.session.exec(statement).all()]

    def get_by_user(self, user_id: int) -> list[Transaction]:
        statement = (
            select(TransactionModel)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.deleted_at.is_(None))
            .order_by(TransactionModel.created_at.desc())
        )
        return self._list(statement)

    @staticmethod
    def _within(statement, start: Optional[date], end: Optional[date]):
        if start is not None:
            statement = statement.where(TransactionModel.transaction_date >= start)
        if end is not None:
            statement = statement.where(TransactionModel.transaction_date <= end)
        return statement

    def get_by_user_page(
        self, user_id: int, offset: int, limit: int,
        start: Optional[date] = None, end: Optional[date] = None,
        category: Optional[BudgetCategory] = None,
    ) -> list[Transaction]:
        statement = (
            select(TransactionModel)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.deleted_at.is_(None))
        )
        if category is not None:
            statement = statement.where(TransactionModel.category == category)
        statement = (
            self._within(statement, start, end)
            .order_by(
                TransactionModel.transaction_date.desc(),
                TransactionModel.created_at.desc(),
                TransactionModel.id.desc(),
            )
            .offset(offset)
            .limit(limit)
        )
        return self._list(statement)

    def count_by_user(
        self, user_id: int, start: Optional[date] = None, end: Optional[date] = None,
        category: Optional[BudgetCategory] = None,
    ) -> int:
        statement = (
            select(func.count())
            .select_from(TransactionModel)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.deleted_at.is_(None))
        )
        if category is not None:
            statement = statement.where(TransactionModel.category == category)
        return self.session.exec(self._within(statement, start, end)).one()

    def get_by_user_between(self, user_id: int, start: date, end: date) -> list[Transaction]:
        statement = (
            select(TransactionModel)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.deleted_at.is_(None))
            .where(TransactionModel.transaction_date >= start)
            .where(TransactionModel.transaction_date <= end)
            .order_by(TransactionModel.transaction_date.desc(), TransactionModel.created_at.desc())
        )
        return self._list(statement)

    def _get_row(self, transaction_id: int, user_id: int) -> Optional[TransactionModel]:
        statement = (
            select(TransactionModel)
            .where(TransactionModel.id == transaction_id)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.deleted_at.is_(None))
        )
        return self.session.exec(statement).first()

    def get_by_id(self, transaction_id: int, user_id: int) -> Optional[Transaction]:
        row = self._get_row(transaction_id, user_id)
        return to_entity(row, Transaction) if row else None

    def update(self, transaction: Transaction) -> Transaction:
        return self._save(transaction, TransactionModel)

    def delete(self, transaction_id: int, user_id: int) -> bool:
        row = self._get_row(transaction_id, user_id)
        if not row:
            return False
        row.deleted_at = datetime.now(timezone.utc)
        self.session.add(row)
        self.session.flush()
        return True

    def get_by_idempotency_key(self, user_id: int, key: str) -> Optional[Transaction]:
        """Deleted rows included: the key stays taken (UNIQUE), so a retry gets the original, not a 500."""
        statement = (
            select(TransactionModel)
            .where(TransactionModel.user_id == user_id)
            .where(TransactionModel.idempotency_key == key)
        )
        row = self.session.exec(statement).first()
        return to_entity(row, Transaction) if row else None

    def mono_transaction_exists(self, mono_id: str) -> bool:
        statement = select(TransactionModel.id).where(TransactionModel.mono_transaction_id == mono_id)
        return self.session.exec(statement).first() is not None

    def get_by_mono_transaction_id(self, mono_id: str) -> Optional[Transaction]:
        """Find a non-deleted transaction by Monobank transaction ID."""
        statement = (
            select(TransactionModel)
            .where(TransactionModel.mono_transaction_id == mono_id)
            .where(TransactionModel.deleted_at.is_(None))
        )
        row = self.session.exec(statement).first()
        return to_entity(row, Transaction) if row else None
