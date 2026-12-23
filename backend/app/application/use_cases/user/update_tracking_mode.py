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


_UAH = 980


def _pick_main_account(accounts: list[dict]) -> Optional[str]:
    """Return account ID of the primary card: a hryvnia card first (budgets are kept in UAH and bank amounts come in
    the account's currency), then black > white > first available."""
    uah = [a for a in accounts if a.get("currencyCode", _UAH) == _UAH]
    for candidates in (uah, accounts):
        for preferred_type in ("black", "white"):
            for account in candidates:
                if account.get("type") == preferred_type:
                    return account.get("id")
    return (uah or accounts)[0].get("id") if accounts else None


async def unregister_bank_webhook(user: User, encryption: IEncryptionService, gateway: IPaymentGateway) -> None:
    """Ask the bank to stop pushing this user's card transactions to us (account deleted / back to MANUAL).
    Best effort: a failure is logged and never blocks the user's action."""
    if not user.mono_token or not user.webhook_hash or not webhook_url_for(user.webhook_hash):
        return   # no public URL, so no webhook was registered
    try:
        ok = await gateway.register_webhook(encryption.decrypt(user.mono_token), "")
    except Exception as exc:   # an undecryptable token or a network error
        logger.warning("monobank_webhook_not_removed", user_id=user.id, error=type(exc).__name__)
        return
    if not ok:
        logger.warning("monobank_webhook_not_removed", user_id=user.id)


class UpdateTrackingModeUseCase:
    """Switch tracking mode; AUTO validates and stores the Monobank token and webhook."""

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
        """Apply the settings and save the user. Raises ValueError (missing or invalid token for AUTO mode)."""
        return self.save(await self.apply(user, dto))

    def save(self, user: User) -> User:
        """The blocking part (database): the endpoint runs it in the thread pool, off the event loop."""
        return self.user_repo.update(user)

    async def apply(self, user: User, dto: TrackingModeUpdateDTO) -> User:
        """Apply settings to the entity without saving."""
        if dto.cash_reminder_enabled is not None:
            user.cash_reminder_enabled = dto.cash_reminder_enabled

        if dto.advisor_tone is not None:
            tone = dto.advisor_tone.strip().upper()
            if tone not in ADVISOR_TONES:
                raise ValueError("advisor_tone must be ACCOUNTANT or BUDDY")
            user.advisor_tone = tone

        if dto.income_mode is not None:
            user.income_mode = dto.income_mode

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
            await unregister_bank_webhook(user, self.encryption_handler, self.monobank_gateway)
            user.mono_token = None
            user.mono_account_id = None
            user.webhook_hash = None   # the address the bank holds becomes dead; AUTO again issues a new one
            user.tracking_mode = TrackingMode.MANUAL

        else:
            raise ValueError(f"Invalid tracking mode: {dto.tracking_mode}")

        return user
