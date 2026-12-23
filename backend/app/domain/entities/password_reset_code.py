"""PasswordResetCode entity: a one-time code that lets a user set a new password."""
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Optional

from app.domain.entities._common import utcnow


def _aware(moment: datetime) -> datetime:
    """SQLite gives naive datetimes back; every stored time is UTC."""
    return moment if moment.tzinfo else moment.replace(tzinfo=timezone.utc)


@dataclass(eq=False)
class PasswordResetCode:
    user_id: int
    code_hash: str
    expires_at: datetime
    id: Optional[int] = None
    attempts: int = 0
    used_at: Optional[datetime] = None
    created_at: datetime = field(default_factory=utcnow)

    def is_usable(self, now: datetime, max_attempts: int) -> bool:
        return self.used_at is None and self.attempts < max_attempts and _aware(self.expires_at) > now

    def age_seconds(self, now: datetime) -> float:
        return (now - _aware(self.created_at)).total_seconds()
