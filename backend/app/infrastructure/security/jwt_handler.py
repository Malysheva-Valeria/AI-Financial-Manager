"""JWT access and refresh tokens (PyJWT, HS256).
Refresh tokens carry a jti stored server-side for revocation."""
from datetime import datetime, timedelta, timezone
from typing import Optional
from uuid import uuid4

import jwt

from app.core.config import settings
from app.domain.errors import InvalidTokenError
from app.domain.interfaces.token_service import ITokenService, IssuedRefreshToken, TokenClaims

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

    def create_access_token(self, user_id: int, version: int = 0, expires_delta: Optional[timedelta] = None) -> str:
        now = datetime.now(timezone.utc)
        payload = {"sub": str(user_id), "ver": int(version), "exp": now + (expires_delta or self.access_ttl),
                   "iat": now}
        return jwt.encode(payload, self.secret_key, algorithm=self.algorithm)

    def create_refresh_token(self, user_id: int, version: int = 0) -> IssuedRefreshToken:
        """`type: refresh` keeps it from being used as an access token; `jti` identifies it server-side."""
        now = datetime.now(timezone.utc)
        jti = uuid4().hex
        expires_at = now + self.refresh_ttl
        payload = {
            "sub": str(user_id),
            "ver": int(version),
            "type": REFRESH_TYPE,
            "jti": jti,
            "exp": expires_at,
            "iat": now,
        }
        return IssuedRefreshToken(jwt.encode(payload, self.secret_key, algorithm=self.algorithm), jti, expires_at)

    def decode_access_token(self, token: str) -> TokenClaims:
        payload = self._decode(token)
        if payload.get("type") == REFRESH_TYPE:
            raise InvalidTokenError("a refresh token cannot be used as an access token")
        return self._claims(payload)

    def decode_refresh_token(self, token: str) -> TokenClaims:
        payload = self._decode(token)
        if payload.get("type") != REFRESH_TYPE:
            raise InvalidTokenError("not a refresh token")
        claims = self._claims(payload)
        if not claims.jti:
            raise InvalidTokenError("refresh token has no id")
        return claims

    def _decode(self, token: str) -> dict:
        try:
            return jwt.decode(token, self.secret_key, algorithms=[self.algorithm],
                              options={"require": ["exp", "iat", "sub"]})
        except jwt.PyJWTError as exc:
            raise InvalidTokenError(str(exc)) from exc

    @staticmethod
    def _claims(payload: dict) -> TokenClaims:
        # Tokens issued before ids were used (sub = email) are refused: the client signs in again once.
        subject, version = payload.get("sub"), payload.get("ver")
        if not isinstance(subject, str) or not subject.isdigit() or not isinstance(version, int):
            raise InvalidTokenError("token has no valid subject")
        exp = payload.get("exp")
        return TokenClaims(
            user_id=int(subject),
            version=version,
            issued_at=datetime.fromtimestamp(payload["iat"], tz=timezone.utc),
            jti=payload.get("jti"),
            expires_at=datetime.fromtimestamp(exp, tz=timezone.utc) if exp is not None else None,
        )
