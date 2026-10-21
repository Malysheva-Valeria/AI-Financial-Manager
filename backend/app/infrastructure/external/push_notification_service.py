"""
APNs push delivery (HTTP/2 + ES256 provider token). Inactive unless configured — see
`ApnsConfig.is_configured` — in which case the app uses a no-op notifier.

Sends happen on a short-lived background thread so a slow APNs response never blocks an API
request. A 410 (Unregistered) / 400 BadDeviceToken response deletes the stale token.
"""
import threading
import time
from dataclasses import dataclass
from typing import Callable, Optional

import httpx
import structlog
from jose import jwt

from app.core.config import settings
from app.domain.interfaces.notification_service import INotificationService

logger = structlog.get_logger()

PROD_HOST = "https://api.push.apple.com"
SANDBOX_HOST = "https://api.sandbox.push.apple.com"
_TOKEN_TTL_SECONDS = 50 * 60       # APNs requires a fresh provider token at most every 60 minutes
_STALE_REASONS = {"Unregistered", "BadDeviceToken", "DeviceTokenNotForTopic"}


@dataclass
class ApnsConfig:
    key_id: Optional[str]
    team_id: Optional[str]
    bundle_id: Optional[str]
    key_pem: Optional[str]
    use_sandbox: bool = True

    @property
    def is_configured(self) -> bool:
        return all([self.key_id, self.team_id, self.bundle_id, self.key_pem])

    @classmethod
    def from_settings(cls) -> "ApnsConfig":
        pem = settings.apns_key
        if not pem and settings.apns_key_path:
            try:
                with open(settings.apns_key_path) as f:
                    pem = f.read()
            except OSError as exc:
                logger.error("apns_key_unreadable", error=str(exc))
        return cls(settings.apns_key_id, settings.apns_team_id, settings.apns_bundle_id, pem,
                   settings.apns_use_sandbox)


class ApnsNotificationService(INotificationService):
    def __init__(
        self,
        config: ApnsConfig,
        list_tokens: Callable[[int], list[str]],
        delete_token: Callable[[str], bool],
        client: Optional[httpx.Client] = None,
        run_async: bool = True,
    ):
        self.config = config
        self._list_tokens = list_tokens
        self._delete_token = delete_token
        self._client = client
        self._run_async = run_async
        self._jwt: Optional[tuple[str, float]] = None

    def _provider_token(self) -> str:
        now = time.time()
        if self._jwt and now - self._jwt[1] < _TOKEN_TTL_SECONDS:
            return self._jwt[0]
        token = jwt.encode(
            {"iss": self.config.team_id, "iat": int(now)},
            self.config.key_pem,
            algorithm="ES256",
            headers={"kid": self.config.key_id},
        )
        self._jwt = (token, now)
        return token

    def send_push_notification(self, user_id: str, title: str, body: str) -> None:
        if not self.config.is_configured:
            return
        try:
            tokens = self._list_tokens(int(user_id))
        except Exception as exc:
            logger.error("apns_token_lookup_failed", error=str(exc))
            return
        if not tokens:
            return
        if self._run_async:
            threading.Thread(target=self._deliver, args=(tokens, title, body), daemon=True).start()
        else:
            self._deliver(tokens, title, body)

    def _deliver(self, tokens: list[str], title: str, body: str) -> None:
        host = SANDBOX_HOST if self.config.use_sandbox else PROD_HOST
        headers = {
            "authorization": f"bearer {self._provider_token()}",
            "apns-topic": self.config.bundle_id,
            "apns-push-type": "alert",
        }
        payload = {"aps": {"alert": {"title": title, "body": body}, "sound": "default"}}
        client = self._client or httpx.Client(http2=True, timeout=10)
        try:
            for token in tokens:
                try:
                    r = client.post(f"{host}/3/device/{token}", json=payload, headers=headers)
                except httpx.HTTPError as exc:
                    logger.error("apns_request_failed", error=str(exc))
                    continue
                if r.status_code == 200:
                    continue
                reason = ""
                try:
                    reason = r.json().get("reason", "")
                except ValueError:
                    pass
                logger.warning("apns_rejected", status=r.status_code, reason=reason)
                if r.status_code == 410 or reason in _STALE_REASONS:
                    self._delete_token(token)
        finally:
            if self._client is None:
                client.close()
