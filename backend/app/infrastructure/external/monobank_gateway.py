import httpx
from app.core.config import settings

class MonobankGateway:
    """
    Gateway for interacting with Monobank Public API.
    """

    BASE_URL = settings.monobank_api_url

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
                response = await client.get(url, headers=headers)
                return response.status_code == 200
            except httpx.RequestError:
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
                response = await client.get(url, headers=headers)
                if response.status_code == 200:
                    return response.json()
            except httpx.RequestError:
                pass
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
                if response.status_code == 200:
                    return response.json()
                return []
            except httpx.RequestError:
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
                response = await client.post(url, headers=headers, json=payload)
                return response.status_code == 200
            except httpx.RequestError:
                return False
