"""DeviceToken entity: an APNs token of one of the user's devices."""
from dataclasses import dataclass, field
from datetime import datetime
from typing import Optional

from app.domain.entities._common import utcnow
from app.domain.errors import DomainValidationError


@dataclass(eq=False)
class DeviceToken:
    user_id: int
    token: str
    id: Optional[int] = None
    language: str = "uk"  # UI language of the device (uk/en): used for push texts
    created_at: datetime = field(default_factory=utcnow)

    def __post_init__(self) -> None:
        if not (self.token or "").strip():
            raise DomainValidationError("Device token cannot be empty")
