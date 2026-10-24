from typing import Optional
from app.domain.interfaces.repositories import IUserRepository
from app.domain.entities import User
from app.domain.interfaces.token_service import ITokenService


class RefreshTokenUseCase:
    """
    Use Case for exchanging a valid refresh token for a new access/refresh
    token pair. Rejects the token outright (InvalidTokenError) if it's expired,
    malformed, or not actually a refresh token.
    """

    def __init__(self, user_repo: IUserRepository, token_service: ITokenService):
        self.user_repo = user_repo
        self.token_service = token_service

    def execute(self, refresh_token: str) -> Optional[User]:
        """
        Validate a refresh token and return the user it belongs to.

        Args:
            refresh_token: The refresh token to exchange

        Returns:
            User: if the token is valid and the user still exists
            None: if the token is valid but the user was since deleted

        Raises:
            InvalidTokenError: if the token itself is invalid, expired, or
                               not a refresh token
        """
        email = self.token_service.decode_refresh_token(refresh_token)
        return self.user_repo.get_by_email(email)
