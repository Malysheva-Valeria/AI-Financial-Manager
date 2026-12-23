"""User entity: an account and its Monobank connection."""
from dataclasses import dataclass, field
from datetime import datetime
from typing import Optional

from app.domain.entities._common import utcnow
from app.domain.value_objects.tracking_mode import TrackingMode
from app.domain.errors import DomainValidationError

MIN_PASSWORD_HASH_LENGTH = 60  # bcrypt
MIN_WEBHOOK_HASH_LENGTH = 16
ADVISOR_TONES = ("ACCOUNTANT", "BUDDY")
INCOME_MODES = ("MONTHLY", "IRREGULAR")


@dataclass(eq=False)
class User:
    email: str
    password_hash: str
    id: Optional[int] = None
    tracking_mode: TrackingMode = TrackingMode.MANUAL
    mono_token: Optional[str] = None
    mono_account_id: Optional[str] = None
    webhook_hash: Optional[str] = None
    cash_reminder_enabled: bool = False
    is_premium: bool = False
    advisor_tone: str = "ACCOUNTANT"   # ACCOUNTANT (formal) or BUDDY (casual, teasing)
    income_mode: str = "MONTHLY"       # MONTHLY salary, or IRREGULAR (pocket money, gigs)
    token_version: int = 0             # stamped into tokens; bumping it signs the user out everywhere
    created_at: datetime = field(default_factory=utcnow)
    updated_at: datetime = field(default_factory=utcnow)

    def __post_init__(self) -> None:
        self.validate()

    def validate(self) -> None:
        self.email = (self.email or "").strip().lower()
        if "@" not in self.email:
            raise DomainValidationError("Email must be a valid address")
        if len(self.password_hash or "") < MIN_PASSWORD_HASH_LENGTH:
            raise DomainValidationError("Invalid password hash - bcrypt hashes are 60 chars minimum")
        self.advisor_tone = (self.advisor_tone or "ACCOUNTANT").upper()
        if self.advisor_tone not in ADVISOR_TONES:
            raise DomainValidationError("Advisor tone must be ACCOUNTANT or BUDDY")
        self.income_mode = (self.income_mode or "MONTHLY").upper()
        if self.income_mode not in INCOME_MODES:
            raise DomainValidationError("Income mode must be MONTHLY or IRREGULAR")
        if self.mono_token is not None and not self.mono_token.strip():
            raise DomainValidationError("Monobank token cannot be empty string")
        if self.webhook_hash is not None:
            if not self.webhook_hash.isalnum():
                raise DomainValidationError("Webhook hash must be alphanumeric")
            if len(self.webhook_hash) < MIN_WEBHOOK_HASH_LENGTH:
                raise DomainValidationError(f"Webhook hash must be at least {MIN_WEBHOOK_HASH_LENGTH} characters")

    @property
    def is_monobank_connected(self) -> bool:
        return self.tracking_mode.is_automatic and bool(self.mono_token)

    def __repr__(self) -> str:  # never include the password hash or tokens
        return f"User(id={self.id}, email={self.email}, tracking_mode={self.tracking_mode.value})"
