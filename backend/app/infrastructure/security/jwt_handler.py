"""JWT access and refresh tokens (python-jose)."""
from datetime import datetime, timedelta, timezone
from typing import Optional
from uuid import uuid4

from jose import JWTError, jwt

from app.core.config import settings
from app.domain.errors import InvalidTokenError
from app.domain.interfaces.token_service import ITokenService

REFRESH_TYPE = "refresh"


class JwtTokenService(ITokenService):
    def __init__(
        self,
        secret_key: Optional[str] = None,
        algorithm: Optional[str] = None,
        access_expire_minutes: Optional[int] = None,
        refresh_expire_days: Optional[int] = None,
    ):
        self.secret_key = secret_key or settings.secret_key
        self.algorithm = algorithm or settings.algorithm
        self.access_ttl = timedelta(minutes=access_expire_minutes or settings.access_token_expire_minutes)
        self.refresh_ttl = timedelta(days=refresh_expire_days or settings.refresh_token_expire_days)

    def create_access_token(self, email: str, expires_delta: Optional[timedelta] = None) -> str:
        """Payload: `sub` (email), `exp`, `iat`."""
        now = datetime.now(timezone.utc)
        payload = {"sub": email, "exp": now + (expires_delta or self.access_ttl), "iat": now}
        return jwt.encode(payload, self.secret_key, algorithm=self.algorithm)

    def create_refresh_token(self, email: str) -> str:
        """Carries `type: refresh` so it cannot be used as an access token, and a random `jti`
        so two tokens minted for the same user in the same second still differ."""
        now = datetime.now(timezone.utc)
        payload = {
            "sub": email,
            "type": REFRESH_TYPE,
            "jti": uuid4().hex,
            "exp": now + self.refresh_ttl,
            "iat": now,
        }
        return jwt.encode(payload, self.secret_key, algorithm=self.algorithm)

    def decode_access_token(self, token: str) -> str:
        payload = self._decode(token)
        if payload.get("type") == REFRESH_TYPE:
            raise InvalidTokenError("a refresh token cannot be used as an access token")
        return self._subject(payload)

    def decode_refresh_token(self, token: str) -> str:
        payload = self._decode(token)
        if payload.get("type") != REFRESH_TYPE:
            raise InvalidTokenError("not a refresh token")
        return self._subject(payload)

    def _decode(self, token: str) -> dict:
        try:
            return jwt.decode(token, self.secret_key, algorithms=[self.algorithm])
        except JWTError as exc:
            raise InvalidTokenError(str(exc)) from exc

    @staticmethod
    def _subject(payload: dict) -> str:
        email = payload.get("sub")
        if not email:
            raise InvalidTokenError("token has no subject")
        return email
