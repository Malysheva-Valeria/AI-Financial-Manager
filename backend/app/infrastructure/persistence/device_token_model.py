"""APNs device tokens (one user can have several devices)."""
from datetime import datetime, timezone
from typing import Optional
from sqlmodel import SQLModel, Field, Column
from sqlalchemy import String, DateTime, ForeignKey


class DeviceTokenModel(SQLModel, table=True):
    __tablename__ = "device_tokens"

    id: Optional[int] = Field(default=None, primary_key=True)
    user_id: int = Field(
        sa_column=Column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    )
    token: str = Field(sa_column=Column(String(200), nullable=False, unique=True))
    language: str = Field(
        default="uk",
        sa_column=Column(String(2), nullable=False, server_default="uk"),
        description="UI language of the device (uk/en) — used for push texts",
    )
    created_at: datetime = Field(
        default_factory=lambda: datetime.now(timezone.utc),
        sa_column=Column(DateTime(timezone=True), nullable=False),
    )
