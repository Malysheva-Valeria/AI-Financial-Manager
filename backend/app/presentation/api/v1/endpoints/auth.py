"""Sign-up, sign-in, token refresh and sign-out.
Sync endpoints so bcrypt and DB calls run in the thread pool."""
from typing import Annotated, Optional
from fastapi import APIRouter, Depends, HTTPException, Response, status
from pydantic import ValidationError
from fastapi.security import OAuth2PasswordRequestForm

from app.presentation.api.v1.schemas.auth_schema import (
    UserRegisterRequest, TokenResponse, UserLoginRequest, RefreshTokenRequest,
    ForgotPasswordRequest, ResetPasswordRequest,
)
from app.application.use_cases.auth.password_reset import InvalidResetCodeError, PasswordReset
from app.application.dto.auth_dto import RegisterUserDTO, LoginUserDTO
from app.application.use_cases.auth.register_user import RegisterUserUseCase
from app.application.use_cases.auth.login_user import LoginUserUseCase
from app.application.use_cases.auth.session_tokens import SessionTokens, TokenPair
from app.core.config import settings
from app.domain.errors import InvalidTokenError
from app.domain.interfaces.password_hasher import IPasswordHasher
from app.domain.interfaces.rate_limiter import IRateLimiter
from app.domain.interfaces.repositories import IUserRepository
from app.domain.interfaces.unit_of_work import IUnitOfWork
from app.presentation.api.dependencies import (
    get_login_limiter, get_password_hasher, get_password_reset, get_session_tokens, get_unit_of_work,
    get_user_repository,
)
import structlog

logger = structlog.get_logger()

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


def _response(pair: TokenPair) -> TokenResponse:
    return TokenResponse(access_token=pair.access_token, refresh_token=pair.refresh_token, token_type="bearer")


@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
def register(
    request: UserRegisterRequest,
    repo: IUserRepository = Depends(get_user_repository),
    hasher: IPasswordHasher = Depends(get_password_hasher),
    sessions: SessionTokens = Depends(get_session_tokens),
    uow: IUnitOfWork = Depends(get_unit_of_work),
) -> TokenResponse:
    """Register a user and return a token pair."""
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

    return _response(sessions.issue(user))   # immediate login


def _sign_in(email: str, password: str, repo, hasher, sessions: SessionTokens, limiter) -> TokenResponse:
    _throttle_login(limiter, email)
    dto = _login_dto(email, password)
    if dto is None:
        raise _BAD_CREDENTIALS
    user = LoginUserUseCase(repo, hasher).execute(dto)
    if not user:
        raise _BAD_CREDENTIALS
    return _response(sessions.issue(user))


@router.post("/token", response_model=TokenResponse)
def login_form(
    form_data: Annotated[OAuth2PasswordRequestForm, Depends()],
    repo: IUserRepository = Depends(get_user_repository),
    hasher: IPasswordHasher = Depends(get_password_hasher),
    sessions: SessionTokens = Depends(get_session_tokens),
    limiter: IRateLimiter = Depends(get_login_limiter),
) -> TokenResponse:
    """OAuth2 form login (Swagger UI)."""
    return _sign_in(form_data.username, form_data.password, repo, hasher, sessions, limiter)


@router.post("/login", response_model=TokenResponse)
def login_json(
    request: UserLoginRequest,
    repo: IUserRepository = Depends(get_user_repository),
    hasher: IPasswordHasher = Depends(get_password_hasher),
    sessions: SessionTokens = Depends(get_session_tokens),
    limiter: IRateLimiter = Depends(get_login_limiter),
) -> TokenResponse:
    """JSON login for mobile clients."""
    return _sign_in(request.email, request.password, repo, hasher, sessions, limiter)


@router.post("/refresh", response_model=TokenResponse)
def refresh_access_token(
    request: RefreshTokenRequest,
    sessions: SessionTokens = Depends(get_session_tokens),
) -> TokenResponse:
    """Rotate a refresh token; reusing a spent token ends all sessions."""
    try:
        return _response(sessions.refresh(request.refresh_token))
    except InvalidTokenError:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Could not validate refresh token",
            headers={"WWW-Authenticate": "Bearer"},
        )


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
def logout(
    request: RefreshTokenRequest,
    sessions: SessionTokens = Depends(get_session_tokens),
) -> Response:
    """Sign out this device: its refresh token is revoked on the server. Always 204 (safe to repeat)."""
    sessions.revoke(request.refresh_token)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/password/forgot", status_code=status.HTTP_202_ACCEPTED)
def forgot_password(
    request: ForgotPasswordRequest,
    reset: PasswordReset = Depends(get_password_reset),
    limiter: IRateLimiter = Depends(get_login_limiter),
) -> dict:
    """Email a reset code. Same answer for unknown emails, so accounts can't be enumerated."""
    retry_after = limiter.check(f"reset:{request.email}", settings.login_attempts_per_minute)
    if retry_after:
        raise HTTPException(status_code=status.HTTP_429_TOO_MANY_REQUESTS, detail="Too many requests",
                            headers={"Retry-After": str(int(retry_after) + 1)})
    try:
        reset.request(request.email)
    except Exception as exc:   # SMTP down: the user just asks again; don't leak which emails exist
        logger.error("password_reset_email_failed", error=str(exc))
    return {"detail": "If the account exists, a code has been sent"}


@router.post("/password/reset", response_model=TokenResponse)
def reset_password(
    request: ResetPasswordRequest,
    reset: PasswordReset = Depends(get_password_reset),
    sessions: SessionTokens = Depends(get_session_tokens),
    limiter: IRateLimiter = Depends(get_login_limiter),
) -> TokenResponse:
    """Set a new password with the emailed code; signs out other devices and signs this one in."""
    _throttle_login(limiter, request.email)
    try:
        user = reset.confirm(request.email, request.code, request.new_password)
    except InvalidResetCodeError:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Invalid or expired code")
    return _response(sessions.issue(user))
