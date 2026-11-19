"""RefreshToken entity: one issued refresh token, identified by its random `jti`."""
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Optional

from app.domain.entities._common import utcnow


def _aware(moment: datetime) -> datetime:
    """SQLite gives naive datetimes back; every stored time is UTC."""
    return moment if moment.tzinfo else moment.replace(tzinfo=timezone.utc)


@dataclass(eq=False)
class RefreshToken:
    jti: str
    user_id: int
    expires_at: datetime
    revoked_at: Optional[datetime] = None
    # Successor jti after rotation; None when signed out, own jti when superseded.
    replaced_by: Optional[str] = None
    created_at: datetime = field(default_factory=utcnow)

    @property
    def is_revoked(self) -> bool:
        return self.revoked_at is not None

    @property
    def is_superseded(self) -> bool:
        return self.is_revoked and self.replaced_by == self.jti

    @property
    def is_rotated(self) -> bool:
        """Exchanged for a successor (not signed out, not superseded)."""
        return self.is_revoked and self.replaced_by is not None and self.replaced_by != self.jti

    def rotated_within(self, seconds: float, now: Optional[datetime] = None) -> bool:
        """Rotated (not signed out, not superseded) less than `seconds` ago."""
        if not self.is_rotated or self.revoked_at is None:
            return False
        return ((now or utcnow()) - _aware(self.revoked_at)).total_seconds() < seconds

    def is_expired(self, now: Optional[datetime] = None) -> bool:
        return _aware(self.expires_at) <= (now or utcnow())
