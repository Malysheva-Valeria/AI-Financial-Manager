"""Translation between domain entities and SQLModel rows.

Entity fields mirror the table columns one to one, so the mapping is generic:
entity -> row for inserts, row -> entity for reads, and a copy of the persisted
state back onto the caller's entity so its id / defaults stay in sync.
"""
from dataclasses import fields
from typing import Type, TypeVar

from sqlmodel import SQLModel

E = TypeVar("E")
M = TypeVar("M", bound=SQLModel)

def to_entity(row: SQLModel, entity_cls: Type[E]) -> E:
    return entity_cls(**{f.name: getattr(row, f.name) for f in fields(entity_cls)})


def to_row(entity, row_cls: Type[M]) -> M:
    return row_cls(**{f.name: getattr(entity, f.name) for f in fields(entity)})


def apply_to_row(entity, row: SQLModel) -> None:
    """Copy every field except the primary key onto an already persisted row."""
    for f in fields(entity):
        if f.name != "id":
            setattr(row, f.name, getattr(entity, f.name))


def sync_entity(entity, row: SQLModel) -> None:
    """Copy the persisted state (generated id, defaults) back onto the entity."""
    for f in fields(entity):
        setattr(entity, f.name, getattr(row, f.name))
