from fastapi import APIRouter, Depends, HTTPException, status
from app.presentation.api.dependencies import get_current_user
from app.core.database import get_session
from app.presentation.api.v1.schemas.auth_schema import UserResponse
from app.infrastructure.persistence.user_model import UserModel
from app.application.dto.auth_dto import TrackingModeUpdateDTO
from app.application.use_cases.user.update_tracking_mode import UpdateTrackingModeUseCase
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
