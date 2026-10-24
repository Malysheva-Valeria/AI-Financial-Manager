from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from app.application.dto.auth_dto import TrackingModeUpdateDTO
from app.application.services.user_service import UserService
from app.domain.entities import User
from app.presentation.api.dependencies import get_current_user, get_user_service
from app.presentation.api.v1.schemas.auth_schema import UserResponse

router = APIRouter()


@router.get("/me", response_model=UserResponse)
async def get_current_user_profile(
    current_user: User = Depends(get_current_user)
) -> User:
    """
    Get current user profile.

    Requires valid JWT token.
    Returns user details (excluding sensitive data).
    """
    return current_user


@router.put("/me/settings", response_model=UserResponse)
async def update_settings(
    dto: TrackingModeUpdateDTO,
    current_user: User = Depends(get_current_user),
    service: UserService = Depends(get_user_service),
) -> User:
    """
    Update tracking mode (AUTO/MANUAL).

    - **AUTO**: Requires valid 'mono_token'.
    - **MANUAL**: Clears stored token.
    """
    try:
        return await service.update_tracking_mode(current_user, dto)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


class DeviceTokenBody(BaseModel):
    token: str = Field(..., min_length=20, max_length=200, pattern=r"^[0-9a-fA-F]+$",
                       description="APNs device token (hex)")
    language: str = Field("uk", pattern=r"^(uk|en)$", description="UI language for push texts")


@router.post("/me/device-token", status_code=status.HTTP_204_NO_CONTENT)
def register_device_token(
    body: DeviceTokenBody,
    current_user: User = Depends(get_current_user),
    service: UserService = Depends(get_user_service),
) -> None:
    """Register this device for push notifications (idempotent)."""
    service.register_device(current_user.id, body.token, body.language)


@router.delete("/me/device-token", status_code=status.HTTP_204_NO_CONTENT)
def unregister_device_token(
    token: str,
    current_user: User = Depends(get_current_user),
    service: UserService = Depends(get_user_service),
) -> None:
    """Stop pushing to this device (call on logout)."""
    service.unregister_device(current_user.id, token)


@router.delete("/me", status_code=status.HTTP_204_NO_CONTENT)
async def delete_account(
    current_user: User = Depends(get_current_user),
    service: UserService = Depends(get_user_service),
) -> None:
    """
    Permanently delete the current user's account.

    Removes the user row along with all of their transactions and budgets
    (cascaded at the database level). This action cannot be undone.
    """
    service.delete_account(current_user)
