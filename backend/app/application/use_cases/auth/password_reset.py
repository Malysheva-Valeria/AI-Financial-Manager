"""Forgotten password: a 6-digit code by email, then a new password.
Answers never reveal whether an email has an account."""
import hashlib
import hmac
import secrets
from datetime import datetime, timedelta, timezone
from typing import Callable, Optional

from app.domain.entities import PasswordResetCode, User
from app.domain.interfaces.email_sender import IEmailSender
from app.domain.interfaces.password_hasher import IPasswordHasher
from app.domain.interfaces.repositories import (
    IPasswordResetRepository, IRefreshTokenRepository, IUserRepository,
)
from app.domain.interfaces.unit_of_work import IUnitOfWork

CODE_TTL = timedelta(minutes=15)
MAX_ATTEMPTS = 5
RESEND_COOLDOWN_SECONDS = 60


class InvalidResetCodeError(Exception):
    """Wrong, expired, used or exhausted code (one answer for all, by design)."""


def _utc_now() -> datetime:
    return datetime.now(timezone.utc)


class PasswordReset:
    def __init__(
        self,
        users: IUserRepository,
        codes: IPasswordResetRepository,
        refresh_tokens: IRefreshTokenRepository,
        hasher: IPasswordHasher,
        email: IEmailSender,
        uow: IUnitOfWork,
        code_key: str,
        clock: Optional[Callable[[], datetime]] = None,
    ):
        self.users, self.codes, self.refresh_tokens = users, codes, refresh_tokens
        self.hasher, self.email, self.uow = hasher, email, uow
        self._key = code_key.encode()
        self._now = clock or _utc_now

    def _digest(self, user_id: int, code: str) -> str:
        return hmac.new(self._key, f"{user_id}:{code}".encode(), hashlib.sha256).hexdigest()

    def request(self, email: str) -> None:
        """Email a new code if the account exists; silently does nothing otherwise."""
        user = self.users.get_by_email(email.strip().lower())
        if user is None or user.id is None:
            return
        now = self._now()
        last = self.codes.latest(user.id)
        if last is not None and last.used_at is None and last.age_seconds(now) < RESEND_COOLDOWN_SECONDS:
            return   # a code was just sent: don't flood the inbox
        code = f"{secrets.randbelow(10**6):06d}"
        with self.uow.transaction():
            self.codes.delete_for_user(user.id)   # only the newest code works
            self.codes.add(PasswordResetCode(
                user_id=user.id, code_hash=self._digest(user.id, code), expires_at=now + CODE_TTL,
            ))
        self.email.send(
            user.email,
            "Код для зміни пароля / Password reset code",
            f"Ваш код: {code}\nYour code: {code}\n\n"
            f"Код діє {int(CODE_TTL.total_seconds() // 60)} хвилин. "
            "Якщо ви не просили змінити пароль, просто проігноруйте цей лист.",
        )

    def confirm(self, email: str, code: str, new_password: str) -> User:
        """Set the new password and end every old session. Raises InvalidResetCodeError."""
        user = self.users.get_by_email(email.strip().lower())
        if user is None or user.id is None:
            raise InvalidResetCodeError()
        now = self._now()
        record = self.codes.latest(user.id)
        if record is None or not record.is_usable(now, MAX_ATTEMPTS):
            raise InvalidResetCodeError()
        if not hmac.compare_digest(record.code_hash, self._digest(user.id, code.strip())):
            with self.uow.transaction():
                record.attempts += 1
                self.codes.update(record)
            raise InvalidResetCodeError()
        with self.uow.transaction():
            record.used_at = now
            self.codes.update(record)
            user.password_hash = self.hasher.hash(new_password)
            user.token_version += 1   # old access tokens stop working
            self.refresh_tokens.revoke_all(user.id, now)
            return self.users.update(user)
