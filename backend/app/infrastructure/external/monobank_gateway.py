import structlog

import httpx
from app.core.config import settings
from app.domain.interfaces.payment_gateway import IPaymentGateway

logger = structlog.get_logger()


class MonobankGateway(IPaymentGateway):
    """Monobank public API client."""

    BASE_URL = settings.monobank_api_url
    REQUEST_TIMEOUT = 10.0

    def _log_failure(self, operation: str, response: httpx.Response) -> None:
        if response.status_code == 401:
            logger.info("monobank_invalid_token", operation=operation)
        elif response.status_code == 429:
            logger.warning("monobank_rate_limited", operation=operation)
        else:
            logger.error(
                "monobank_unexpected_status",
                operation=operation, status_code=response.status_code, body=response.text[:200],
            )

    async def validate_token(self, token: str) -> bool:
        """Validate a token by fetching client info."""
        if not token:
            return False

        url = f"{self.BASE_URL}/personal/client-info"
        headers = {"X-Token": token}

        async with httpx.AsyncClient() as client:
            try:
                response = await client.get(url, headers=headers, timeout=self.REQUEST_TIMEOUT)
            except httpx.TimeoutException:
                logger.warning("monobank_request_timeout", operation="validate_token")
                return False
            except httpx.RequestError as e:
                logger.error("monobank_request_failed", operation="validate_token", error=str(e))
                return False

            if response.status_code == 200:
                return True
            self._log_failure("validate_token", response)
            return False

    async def get_client_info(self, token: str) -> dict | None:
        """Client info with accounts, or None on failure."""
        if not token:
            return None

        url = f"{self.BASE_URL}/personal/client-info"
        headers = {"X-Token": token}

        async with httpx.AsyncClient() as client:
            try:
                response = await client.get(url, headers=headers, timeout=self.REQUEST_TIMEOUT)
            except httpx.TimeoutException:
                logger.warning("monobank_request_timeout", operation="get_client_info")
                return None
            except httpx.RequestError as e:
                logger.error("monobank_request_failed", operation="get_client_info", error=str(e))
                return None

            if response.status_code == 200:
                return response.json()
            self._log_failure("get_client_info", response)
            return None

    async def get_statement(
        self, token: str, account: str, from_ts: int, to_ts: int
    ) -> list[dict]:
        """Statement items for an account and time range; [] on error."""
        if not token or not account:
            return []

        url = f"{self.BASE_URL}/personal/statement/{account}/{from_ts}/{to_ts}"
        headers = {"X-Token": token}

        async with httpx.AsyncClient() as client:
            try:
                response = await client.get(url, headers=headers, timeout=30.0)
            except httpx.TimeoutException:
                logger.warning("monobank_request_timeout", operation="get_statement")
                return []
            except httpx.RequestError as e:
                logger.error("monobank_request_failed", operation="get_statement", error=str(e))
                return []

            if response.status_code == 200:
                return response.json()
            self._log_failure("get_statement", response)
            return []

    async def register_webhook(self, token: str, webhook_url: str) -> bool:
        """Register a webhook URL; an empty URL removes it."""
        if not token:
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
                logger.warning("monobank_request_timeout", operation="register_webhook")
                return False
            except httpx.RequestError as e:
                logger.error("monobank_request_failed", operation="register_webhook", error=str(e))
                return False

            if response.status_code == 200:
                return True
            self._log_failure("register_webhook", response)
            return False
