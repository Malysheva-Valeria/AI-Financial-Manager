import logging

import httpx
from app.core.config import settings

logger = logging.getLogger(__name__)


class MonobankGateway:
    """
    Gateway for interacting with Monobank Public API.
    """

    BASE_URL = settings.monobank_api_url
    REQUEST_TIMEOUT = 10.0

    def _log_failure(self, operation: str, response: httpx.Response) -> None:
        if response.status_code == 401:
            logger.info("Monobank %s: invalid or expired token (401)", operation)
        elif response.status_code == 429:
            logger.warning("Monobank %s: rate limit exceeded (429)", operation)
        else:
            logger.error(
                "Monobank %s: unexpected status %s — %s",
                operation, response.status_code, response.text[:200],
            )

    async def validate_token(self, token: str) -> bool:
        """
        Validates the Monobank API token by fetching client info.
        """
        if not token:
            return False

        url = f"{self.BASE_URL}/personal/client-info"
        headers = {"X-Token": token}

        async with httpx.AsyncClient() as client:
            try:
                response = await client.get(url, headers=headers, timeout=self.REQUEST_TIMEOUT)
            except httpx.TimeoutException:
                logger.warning("Monobank validate_token: request timed out")
                return False
            except httpx.RequestError as e:
                logger.error("Monobank validate_token: request failed — %s", e)
                return False

            if response.status_code == 200:
                return True
            self._log_failure("validate_token", response)
            return False

    async def get_client_info(self, token: str) -> dict | None:
        """
        Fetches full client info including accounts list from Monobank API.

        Returns the parsed JSON dict, or None on failure.
        """
        if not token:
            return None

        url = f"{self.BASE_URL}/personal/client-info"
        headers = {"X-Token": token}

        async with httpx.AsyncClient() as client:
            try:
                response = await client.get(url, headers=headers, timeout=self.REQUEST_TIMEOUT)
            except httpx.TimeoutException:
                logger.warning("Monobank get_client_info: request timed out")
                return None
            except httpx.RequestError as e:
                logger.error("Monobank get_client_info: request failed — %s", e)
                return None

            if response.status_code == 200:
                return response.json()
            self._log_failure("get_client_info", response)
            return None

    async def get_statement(
        self, token: str, account: str, from_ts: int, to_ts: int
    ) -> list[dict]:
        """
        Fetches statement items from Monobank for the given account and time range.

        Returns an empty list on error or rate-limit (HTTP 429).
        """
        if not token or not account:
            return []

        url = f"{self.BASE_URL}/personal/statement/{account}/{from_ts}/{to_ts}"
        headers = {"X-Token": token}

        async with httpx.AsyncClient() as client:
            try:
                response = await client.get(url, headers=headers, timeout=30.0)
            except httpx.TimeoutException:
                logger.warning("Monobank get_statement: request timed out")
                return []
            except httpx.RequestError as e:
                logger.error("Monobank get_statement: request failed — %s", e)
                return []

            if response.status_code == 200:
                return response.json()
            self._log_failure("get_statement", response)
            return []

    async def register_webhook(self, token: str, webhook_url: str) -> bool:
        """
        Registers a webhook URL with Monobank for the given token.

        Returns True on success.
        """
        if not token or not webhook_url:
            return False

        url = f"{self.BASE_URL}/personal/webhook"
        headers = {"X-Token": token}
        payload = {"webHookUrl": webhook_url}

        async with httpx.AsyncClient() as client:
            try:
                response = await client.post(
                    url, headers=headers, json=payload, timeout=self.REQUEST_TIMEOUT
                )
            except httpx.TimeoutException:
                logger.warning("Monobank register_webhook: request timed out")
                return False
            except httpx.RequestError as e:
                logger.error("Monobank register_webhook: request failed — %s", e)
                return False

            if response.status_code == 200:
                return True
            self._log_failure("register_webhook", response)
            return False
