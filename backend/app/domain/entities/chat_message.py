"""ChatMessage entity: one line of the advisor conversation."""
from dataclasses import dataclass, field
from datetime import datetime
from typing import Optional

from app.domain.entities._common import utcnow
from app.domain.errors import DomainValidationError

ROLES = ("user", "assistant")
MAX_TEXT_LENGTH = 4000


@dataclass(eq=False)
class ChatMessage:
    user_id: int
    role: str
    text: str
    id: Optional[int] = None
    meta: Optional[dict] = None    # e.g. {"purchase_total": 440.0} for follow-up questions
    created_at: datetime = field(default_factory=utcnow)

    def __post_init__(self) -> None:
        if self.role not in ROLES:
            raise DomainValidationError(f"Role must be one of {ROLES}")
        self.text = (self.text or "")[:MAX_TEXT_LENGTH]
