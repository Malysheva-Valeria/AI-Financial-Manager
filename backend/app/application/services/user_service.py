from app.application.dto.auth_dto import TrackingModeUpdateDTO
from app.application.use_cases.user.delete_account import DeleteAccountUseCase
from app.application.use_cases.user.update_tracking_mode import UpdateTrackingModeUseCase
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
        self.device_token_repo = device_token_repo
        self._update_tracking_mode = UpdateTrackingModeUseCase(user_repo, encryption, payment_gateway)
        self._delete_account = DeleteAccountUseCase(user_repo)

    async def update_tracking_mode(self, user: User, dto: TrackingModeUpdateDTO) -> User:
        """Raises ValueError for an invalid mode or Monobank token."""
        with self.uow.transaction():
            return await self._update_tracking_mode.execute(user, dto)

    def delete_account(self, user: User) -> None:
        with self.uow.transaction():
            self._delete_account.execute(user)

    def register_device(self, user_id: int, token: str, language: str) -> None:
        with self.uow.transaction():
            self.device_token_repo.upsert(user_id, token.lower(), language)

    def unregister_device(self, user_id: int, token: str) -> None:
        with self.uow.transaction():
            self.device_token_repo.delete(token.lower(), user_id)
