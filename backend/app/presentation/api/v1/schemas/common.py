"""Schemas shared by several endpoints."""
from typing import Any, Generic, List, TypeVar

from pydantic import BaseModel, Field

T = TypeVar("T")


class PaginatedResponse(BaseModel, Generic[T]):
    items: List[T]
    total: int
    page: int
    per_page: int
    total_pages: int


class ErrorResponse(BaseModel):
    """Body of every error the API produces itself (see middleware/error_handler.py)."""
    error: str
    details: dict[str, Any] = Field(default_factory=dict)
    path: str
