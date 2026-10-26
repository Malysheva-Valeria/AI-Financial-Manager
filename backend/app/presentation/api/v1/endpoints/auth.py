from typing import Annotated, Optional
from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import ValidationError
from fastapi.security import OAuth2PasswordRequestForm

from app.presentation.api.v1.schemas.auth_schema import (
    UserRegisterRequest, TokenResponse, UserLoginRequest, RefreshTokenRequest,
)
from app.application.dto.auth_dto import RegisterUserDTO, LoginUserDTO
from app.application.use_cases.auth.register_user import RegisterUserUseCase
from app.application.use_cases.auth.login_user import LoginUserUseCase
from app.application.use_cases.auth.refresh_token import RefreshTokenUseCase
from app.core.config import settings
from app.domain.errors import InvalidTokenError
from app.domain.interfaces.password_hasher import IPasswordHasher
from app.domain.interfaces.rate_limiter import IRateLimiter
from app.domain.interfaces.repositories import IUserRepository
from app.domain.interfaces.token_service import ITokenService
from app.domain.interfaces.unit_of_work import IUnitOfWork
from app.presentation.api.dependencies import (
    get_login_limiter, get_password_hasher, get_token_service, get_unit_of_work, get_user_repository,
)

router = APIRouter()

_BAD_CREDENTIALS = HTTPException(
    status_code=status.HTTP_401_UNAUTHORIZED,
    detail="Incorrect email or password",
    headers={"WWW-Authenticate": "Bearer"},
)


def _throttle_login(limiter: IRateLimiter, email: str) -> None:
    """Too many attempts for one account in a minute: refuse before the password is even checked."""
    retry_after = limiter.check(f"login:{email.strip().lower()}", settings.login_attempts_per_minute)
    if retry_after:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Too many sign-in attempts. Try again in a minute.",
            headers={"Retry-After": str(int(retry_after) + 1)},
        )


def _login_dto(email: str, password: str) -> Optional[LoginUserDTO]:
    """A malformed email can't belong to any account: answer like a wrong password, not with a 500."""
    try:
        return LoginUserDTO(email=email, password=password)
    except ValidationError:
        return None


@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
async def register(
    request: UserRegisterRequest,
    repo: IUserRepository = Depends(get_user_repository),
    hasher: IPasswordHasher = Depends(get_password_hasher),
    tokens: ITokenService = Depends(get_token_service),
    uow: IUnitOfWork = Depends(get_unit_of_work),
) -> TokenResponse:
    """
    Register a new user.
    
    - Returns 403 when registration is closed (REGISTRATION_ENABLED=false)
    - Checks if email exists
    - Creates user with MANUAL tracking mode
    - Returns access token (immediate login)
    """
    if not settings.registration_enabled:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Registration is closed")
    use_case = RegisterUserUseCase(repo, hasher, uow)
    
    dto = RegisterUserDTO(email=request.email, password=request.password)
    
    try:
        user = use_case.execute(dto)
    except ValueError as e:
        # User already exists
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(e)
        )
    except Exception:
        # Unexpected error (DB issues etc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Internal server error"
        )

    # Convert to TokenResponse (Immediate Login)
    return TokenResponse(
        access_token=tokens.create_access_token(email=user.email),
        refresh_token=tokens.create_refresh_token(email=user.email),
        token_type="bearer"
    )

@router.post("/token", response_model=TokenResponse)
async def login_form(
    form_data: Annotated[OAuth2PasswordRequestForm, Depends()],
    repo: IUserRepository = Depends(get_user_repository),
    hasher: IPasswordHasher = Depends(get_password_hasher),
    tokens: ITokenService = Depends(get_token_service),
    limiter: IRateLimiter = Depends(get_login_limiter),
) -> TokenResponse:
    """
    OAuth2 form login — required for Swagger UI auth and iOS URLSession form encoding.
    Accepts: application/x-www-form-urlencoded  (username + password).
    """
    _throttle_login(limiter, form_data.username)
    use_case = LoginUserUseCase(repo, hasher)
    dto = _login_dto(form_data.username, form_data.password)
    if dto is None:
        raise _BAD_CREDENTIALS
    user = use_case.execute(dto)
    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return TokenResponse(
        access_token=tokens.create_access_token(email=user.email),
        refresh_token=tokens.create_refresh_token(email=user.email),
    )


@router.post("/login", response_model=TokenResponse)
async def login_json(
    request: UserLoginRequest,
    repo: IUserRepository = Depends(get_user_repository),
    hasher: IPasswordHasher = Depends(get_password_hasher),
    tokens: ITokenService = Depends(get_token_service),
    limiter: IRateLimiter = Depends(get_login_limiter),
) -> TokenResponse:
    """
    JSON login — preferred endpoint for mobile clients.
    Accepts: application/json  { "email": "...", "password": "..." }
    """
    _throttle_login(limiter, request.email)
    use_case = LoginUserUseCase(repo, hasher)
    dto = _login_dto(request.email, request.password)
    if dto is None:
        raise _BAD_CREDENTIALS
    user = use_case.execute(dto)
    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return TokenResponse(
        access_token=tokens.create_access_token(email=user.email),
        refresh_token=tokens.create_refresh_token(email=user.email),
    )


@router.post("/refresh", response_model=TokenResponse)
async def refresh_access_token(
    request: RefreshTokenRequest,
    repo: IUserRepository = Depends(get_user_repository),
    hasher: IPasswordHasher = Depends(get_password_hasher),
    tokens: ITokenService = Depends(get_token_service),
) -> TokenResponse:
    """
    Exchange a valid refresh token for a new access/refresh token pair
    (refresh tokens rotate on every use).
    """
    use_case = RefreshTokenUseCase(repo, tokens)
    try:
        user = use_case.execute(request.refresh_token)
    except InvalidTokenError:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Could not validate refresh token",
            headers={"WWW-Authenticate": "Bearer"},
        )

    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User not found",
            headers={"WWW-Authenticate": "Bearer"},
        )

    return TokenResponse(
        access_token=tokens.create_access_token(email=user.email),
        refresh_token=tokens.create_refresh_token(email=user.email),
    )
