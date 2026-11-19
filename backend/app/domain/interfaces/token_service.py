import abc
from dataclasses import dataclass
from datetime import datetime
from typing import Optional


@dataclass(frozen=True)
class TokenClaims:
    """Verified token claims."""
    user_id: int
    version: int
    issued_at: datetime
    jti: Optional[str] = None            # refresh tokens only
    expires_at: Optional[datetime] = None


@dataclass(frozen=True)
class IssuedRefreshToken:
    token: str
    jti: str
    expires_at: datetime


class ITokenService(abc.ABC):
    """Issues and validates the access and refresh tokens that identify a user by id + token version."""

    @abc.abstractmethod
    def create_access_token(self, user_id: int, version: int = 0) -> str:
        raise NotImplementedError

    @abc.abstractmethod
    def create_refresh_token(self, user_id: int, version: int = 0) -> IssuedRefreshToken:
        raise NotImplementedError

    @abc.abstractmethod
    def decode_access_token(self, token: str) -> TokenClaims:
        """Raises InvalidTokenError (a refresh token is not accepted here)."""
        raise NotImplementedError

    @abc.abstractmethod
    def decode_refresh_token(self, token: str) -> TokenClaims:
        """Raises InvalidTokenError (an access token is not accepted here)."""
        raise NotImplementedError
