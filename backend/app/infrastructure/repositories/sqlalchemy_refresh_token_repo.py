from datetime import datetime
from typing import Optional

from sqlalchemy import update
from sqlmodel import select

from app.domain.entities import RefreshToken
from app.domain.interfaces.repositories import IRefreshTokenRepository
from app.infrastructure.persistence.mappers import to_entity
from app.infrastructure.persistence.refresh_token_model import RefreshTokenModel
from app.infrastructure.repositories._base import SQLAlchemyRepository


class SQLAlchemyRefreshTokenRepository(SQLAlchemyRepository, IRefreshTokenRepository):
    def add(self, token: RefreshToken) -> RefreshToken:
        return self._insert(token, RefreshTokenModel)

    def get(self, jti: str) -> Optional[RefreshToken]:
        row = self.session.get(RefreshTokenModel, jti)
        return to_entity(row, RefreshToken) if row else None

    def revoke(self, jti: str, at: datetime, replaced_by: Optional[str] = None) -> bool:
        """One conditional UPDATE: of two concurrent refreshes with the same token only one can win."""
        result = self.session.execute(
            update(RefreshTokenModel)
            .where(RefreshTokenModel.jti == jti)
            .where(RefreshTokenModel.revoked_at.is_(None))
            .values(revoked_at=at, replaced_by=replaced_by)
            .execution_options(synchronize_session="fetch")
        )
        return result.rowcount == 1

    def get_for_update(self, jti: str) -> Optional[RefreshToken]:
        """SELECT ... FOR UPDATE (PostgreSQL; SQLite serialises writers anyway), bypassing the identity map."""
        row = self.session.exec(
            select(RefreshTokenModel)
            .where(RefreshTokenModel.jti == jti)
            .with_for_update()
            .execution_options(populate_existing=True)
        ).first()
        return to_entity(row, RefreshToken) if row else None

    def supersede(self, jti: str, at: datetime) -> bool:
        return self.revoke(jti, at, replaced_by=jti)

    def set_replaced_by(self, jti: str, replaced_by: str) -> None:
        row = self.session.get(RefreshTokenModel, jti)
        if row is not None:
            row.replaced_by = replaced_by
            self.session.add(row)
            self.session.flush()

    def revoke_all(self, user_id: int, at: datetime) -> int:
        rows = self.session.exec(
            select(RefreshTokenModel)
            .where(RefreshTokenModel.user_id == user_id)
            .where(RefreshTokenModel.revoked_at.is_(None))
        ).all()
        for row in rows:
            row.revoked_at = at
            self.session.add(row)
        self.session.flush()
        return len(rows)

    def delete_expired(self, user_id: int, now: datetime) -> int:
        rows = self.session.exec(
            select(RefreshTokenModel)
            .where(RefreshTokenModel.user_id == user_id)
            .where(RefreshTokenModel.expires_at < now)
        ).all()
        for row in rows:
            self.session.delete(row)
        self.session.flush()
        return len(rows)
