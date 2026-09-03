from typing import Optional
from app.domain.interfaces.repositories import IUserRepository
from app.infrastructure.persistence.user_model import UserModel
from app.core import security


class RefreshTokenUseCase:
    """
    Use Case for exchanging a valid refresh token for a new access/refresh
    token pair. Rejects the token outright (via security.decode_refresh_token)
    if it's expired, malformed, or not actually a refresh token.
    """

    def __init__(self, user_repo: IUserRepository):
        self.user_repo = user_repo

    def execute(self, refresh_token: str) -> Optional[UserModel]:
        """
        Validate a refresh token and return the user it belongs to.

        Args:
            refresh_token: The refresh token to exchange

        Returns:
            UserModel: if the token is valid and the user still exists
            None: if the token is valid but the user was since deleted

        Raises:
            HTTPException: 401 if the token itself is invalid, expired, or
                            not a refresh token
        """
        email = security.decode_refresh_token(refresh_token)
        return self.user_repo.get_by_email(email)
