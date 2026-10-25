"""Shared persistence helpers for the SQLAlchemy repositories."""
from typing import Type

from sqlalchemy.exc import IntegrityError
from sqlmodel import Session, SQLModel

from app.domain.errors import DuplicateError

from app.infrastructure.persistence.mappers import apply_to_row, sync_entity, to_row


class SQLAlchemyRepository:
    def __init__(self, session: Session):
        self.session = session

    def _insert(self, entity, row_cls: Type[SQLModel]):
        """Stage a new entity; its generated id and defaults are written back onto it (committed by the UoW)."""
        row = to_row(entity, row_cls)
        self.session.add(row)
        try:
            self.session.flush()
        except IntegrityError as exc:
            raise DuplicateError(str(exc.orig)) from exc
        self.session.refresh(row)
        sync_entity(entity, row)
        return entity

    def _save(self, entity, row_cls: Type[SQLModel]):
        """Stage the changes of an already stored entity."""
        row = self.session.get(row_cls, entity.id)
        if row is None:
            raise LookupError(f"{row_cls.__name__} {entity.id} does not exist")
        apply_to_row(entity, row)
        self.session.add(row)
        self.session.flush()
        self.session.refresh(row)
        sync_entity(entity, row)
        return entity
