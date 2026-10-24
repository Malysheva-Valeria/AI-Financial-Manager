import abc
from typing import Optional


class IPaymentGateway(abc.ABC):
    """Port to the payment provider (Monobank) that feeds the app with the user's card transactions."""

    @abc.abstractmethod
    async def validate_token(self, token: str) -> bool:
        """True if the personal API token is accepted by the bank."""
        raise NotImplementedError

    @abc.abstractmethod
    async def get_client_info(self, token: str) -> Optional[dict]:
        """Client profile with its accounts, or None on failure."""
        raise NotImplementedError

    @abc.abstractmethod
    async def get_statement(self, token: str, account: str, from_ts: int, to_ts: int) -> list[dict]:
        """Statement items for the period; empty on error or rate limit."""
        raise NotImplementedError

    @abc.abstractmethod
    async def register_webhook(self, token: str, webhook_url: str) -> bool:
        """Ask the bank to push new transactions to webhook_url."""
        raise NotImplementedError
