import abc


class ITokenService(abc.ABC):
    """Issues and validates the access and refresh tokens that identify a user by email."""

    @abc.abstractmethod
    def create_access_token(self, email: str) -> str:
        raise NotImplementedError

    @abc.abstractmethod
    def create_refresh_token(self, email: str) -> str:
        raise NotImplementedError

    @abc.abstractmethod
    def decode_access_token(self, token: str) -> str:
        """Returns the email. Raises InvalidTokenError (a refresh token is not accepted here)."""
        raise NotImplementedError

    @abc.abstractmethod
    def decode_refresh_token(self, token: str) -> str:
        """Returns the email. Raises InvalidTokenError (an access token is not accepted here)."""
        raise NotImplementedError
