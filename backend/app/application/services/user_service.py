from app.application.dto.auth_dto import TrackingModeUpdateDTO
from app.application.use_cases.user.delete_account import DeleteAccountUseCase
from app.application.use_cases.user.update_tracking_mode import UpdateTrackingModeUseCase, unregister_bank_webhook
from app.domain.entities import User
from app.domain.interfaces.payment_gateway import IPaymentGateway
from app.domain.interfaces.encryption_service import IEncryptionService
from app.domain.interfaces.repositories import IDeviceTokenRepository, IUserRepository
from app.domain.interfaces.unit_of_work import IUnitOfWork


class UserService:
    """Orchestrates account operations: tracking mode, push devices, account deletion."""

    def __init__(
        self,
        user_repo: IUserRepository,
        device_token_repo: IDeviceTokenRepository,
        encryption: IEncryptionService,
        payment_gateway: IPaymentGateway,
        *,
        uow: IUnitOfWork,
    ):
        self.uow = uow
        self.encryption = encryption
        self.payment_gateway = payment_gateway
        self.device_token_repo = device_token_repo
        self._update_tracking_mode = UpdateTrackingModeUseCase(user_repo, encryption, payment_gateway)
        self._delete_account = DeleteAccountUseCase(user_repo)

    async def update_tracking_mode(self, user: User, dto: TrackingModeUpdateDTO) -> User:
        """Raises ValueError for an invalid mode or Monobank token."""
        return self.save_settings(await self.prepare_settings(user, dto))

    async def prepare_settings(self, user: User, dto: TrackingModeUpdateDTO) -> User:
        """The bank calls (async HTTP): the entity gets the new settings, nothing is saved yet.
        Raises ValueError for an invalid mode or Monobank token."""
        return await self._update_tracking_mode.apply(user, dto)

    def save_settings(self, user: User) -> User:
        """Blocking DB part; call from the thread pool in async code."""
        with self.uow.transaction():
            return self._update_tracking_mode.save(user)

    async def disconnect_bank(self, user: User) -> None:
        """Best effort: the bank stops sending this user's transactions (call before deleting the account)."""
        await unregister_bank_webhook(user, self.encryption, self.payment_gateway)

    def delete_account(self, user: User) -> None:
        with self.uow.transaction():
            self._delete_account.execute(user)

    def register_device(self, user_id: int, token: str, language: str) -> None:
        with self.uow.transaction():
            self.device_token_repo.upsert(user_id, token.lower(), language)

    def unregister_device(self, user_id: int, token: str) -> None:
        with self.uow.transaction():
            self.device_token_repo.delete(token.lower(), user_id)
