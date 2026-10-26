import secrets
from typing import Optional

import structlog

from app.core.config import settings

from app.domain.interfaces.repositories import IUserRepository
from app.domain.entities import User
from app.domain.entities.user import ADVISOR_TONES
from app.domain.value_objects.tracking_mode import TrackingMode
from app.application.dto.auth_dto import TrackingModeUpdateDTO
from app.domain.interfaces.payment_gateway import IPaymentGateway
from app.domain.interfaces.encryption_service import IEncryptionService


logger = structlog.get_logger()


def webhook_url_for(webhook_hash: str) -> Optional[str]:
    """Where the bank should push this user's transactions; None when the API has no public HTTPS address."""
    base = (settings.public_base_url or "").strip().rstrip("/")
    if not base.lower().startswith("https://"):
        return None
    return f"{base}{settings.api_v1_str}/webhooks/monobank/{webhook_hash}"


def _pick_main_account(accounts: list[dict]) -> Optional[str]:
    """Return account ID of the primary card (black > white > first available)."""
    for preferred_type in ("black", "white"):
        for account in accounts:
            if account.get("type") == preferred_type:
                return account.get("id")
    return accounts[0].get("id") if accounts else None


class UpdateTrackingModeUseCase:
    """
    Use Case for updating user tracking mode (AUTO/MANUAL).

    When switching to AUTO:
    - Validates the Monobank token
    - Fetches account info to store mono_account_id
    - Generates a unique webhook_hash for per-user webhook URL
    - Encrypts and stores the token
    """

    def __init__(
        self,
        user_repo: IUserRepository,
        encryption_handler: IEncryptionService,
        monobank_gateway: IPaymentGateway,
    ):
        self.user_repo = user_repo
        self.encryption_handler = encryption_handler
        self.monobank_gateway = monobank_gateway

    async def execute(self, user: User, dto: TrackingModeUpdateDTO) -> User:
        """
        Execute mode update.

        Raises:
            ValueError: If token is missing or invalid for AUTO mode.
        """
        if dto.cash_reminder_enabled is not None:
            user.cash_reminder_enabled = dto.cash_reminder_enabled

        if dto.advisor_tone is not None:
            tone = dto.advisor_tone.strip().upper()
            if tone not in ADVISOR_TONES:
                raise ValueError("advisor_tone must be ACCOUNTANT or BUDDY")
            user.advisor_tone = tone

        if dto.tracking_mode is None:
            pass

        elif dto.tracking_mode == TrackingMode.AUTO_MONO:
            if not dto.mono_token:
                raise ValueError("Monobank token is required for AUTO mode")

            is_valid = await self.monobank_gateway.validate_token(dto.mono_token)
            if not is_valid:
                raise ValueError("Invalid Monobank token")

            # Fetch account info to get the primary account ID
            client_info = await self.monobank_gateway.get_client_info(dto.mono_token)
            if client_info:
                accounts = client_info.get("accounts", [])
                account_id = _pick_main_account(accounts)
                if account_id:
                    user.mono_account_id = account_id

            # Generate unique webhook hash (only once — preserve if already set)
            if not user.webhook_hash:
                user.webhook_hash = secrets.token_hex(32)

            user.mono_token = self.encryption_handler.encrypt(dto.mono_token)
            user.tracking_mode = TrackingMode.AUTO_MONO

            # Ask the bank to push new transactions to us. A failure is not fatal: manual sync still works.
            url = webhook_url_for(user.webhook_hash)
            if url and not await self.monobank_gateway.register_webhook(dto.mono_token, url):
                logger.warning("monobank_webhook_not_registered", user_id=user.id)

        elif dto.tracking_mode == TrackingMode.MANUAL:
            user.mono_token = None
            user.mono_account_id = None
            user.webhook_hash = None   # the address the bank holds becomes dead; AUTO again issues a new one
            user.tracking_mode = TrackingMode.MANUAL

        else:
            raise ValueError(f"Invalid tracking mode: {dto.tracking_mode}")

        return self.user_repo.update(user)
