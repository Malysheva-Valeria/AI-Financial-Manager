from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from app.domain.interfaces.repositories import IDeviceTokenRepository
from app.presentation.api.dependencies import get_current_user, get_device_token_repository
from app.core.database import get_session
from app.presentation.api.v1.schemas.auth_schema import UserResponse
from app.infrastructure.persistence.user_model import UserModel
from app.application.dto.auth_dto import TrackingModeUpdateDTO
from app.application.use_cases.user.update_tracking_mode import UpdateTrackingModeUseCase
from app.application.use_cases.user.delete_account import DeleteAccountUseCase
from app.infrastructure.repositories.sqlalchemy_user_repo import SQLAlchemyUserRepository
from app.infrastructure.security.encryption_handler import EncryptionHandler
from app.infrastructure.external.monobank_gateway import MonobankGateway
from sqlmodel import Session

router = APIRouter()

# ... existing GET /me ...
@router.get("/me", response_model=UserResponse)
async def get_current_user_profile(
    current_user: UserModel = Depends(get_current_user)
) -> UserModel:
    """
    Get current user profile.
    
    Requires valid JWT token.
    Returns user details (excluding sensitive data).
    """
    return current_user

@router.put("/me/settings", response_model=UserResponse)
async def update_settings(
    dto: TrackingModeUpdateDTO,
    current_user: UserModel = Depends(get_current_user),
    session: Session = Depends(get_session)
) -> UserModel:
    """
    Update tracking mode (AUTO/MANUAL).
    
    - **AUTO**: Requires valid 'mono_token'.
    - **MANUAL**: Clears stored token.
    """
    repo = SQLAlchemyUserRepository(session)
    encryption = EncryptionHandler()
    gateway = MonobankGateway()
    
    use_case = UpdateTrackingModeUseCase(repo, encryption, gateway)
    
    try:
        updated_user = await use_case.execute(current_user, dto)
        return updated_user
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


class DeviceTokenBody(BaseModel):
    token: str = Field(..., min_length=20, max_length=200, pattern=r"^[0-9a-fA-F]+$",
                       description="APNs device token (hex)")
    language: str = Field("uk", pattern=r"^(uk|en)$", description="UI language for push texts")


@router.post("/me/device-token", status_code=status.HTTP_204_NO_CONTENT)
def register_device_token(
    body: DeviceTokenBody,
    current_user: UserModel = Depends(get_current_user),
    tokens: IDeviceTokenRepository = Depends(get_device_token_repository),
) -> None:
    """Register this device for push notifications (idempotent)."""
    tokens.upsert(current_user.id, body.token.lower(), body.language)


@router.delete("/me/device-token", status_code=status.HTTP_204_NO_CONTENT)
def unregister_device_token(
    token: str,
    current_user: UserModel = Depends(get_current_user),
    tokens: IDeviceTokenRepository = Depends(get_device_token_repository),
) -> None:
    """Stop pushing to this device (call on logout)."""
    tokens.delete(token.lower(), current_user.id)


@router.delete("/me", status_code=status.HTTP_204_NO_CONTENT)
async def delete_account(
    current_user: UserModel = Depends(get_current_user),
    session: Session = Depends(get_session)
) -> None:
    """
    Permanently delete the current user's account.

    Removes the user row along with all of their transactions and budgets
    (cascaded at the database level). This action cannot be undone.
    """
    repo = SQLAlchemyUserRepository(session)
    use_case = DeleteAccountUseCase(repo)
    use_case.execute(current_user)
