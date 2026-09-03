from typing import Annotated
from fastapi import APIRouter, Depends, HTTPException, status
from sqlmodel import Session

from app.core.database import get_session
from app.core import security
from app.presentation.api.v1.schemas.auth_schema import UserRegisterRequest, TokenResponse, UserLoginRequest
from app.application.dto.auth_dto import RegisterUserDTO
from app.application.use_cases.auth.register_user import RegisterUserUseCase
from app.infrastructure.repositories.sqlalchemy_user_repo import SQLAlchemyUserRepository

router = APIRouter()

@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
async def register(
    request: UserRegisterRequest,
    session: Session = Depends(get_session)
) -> TokenResponse:
    """
    Register a new user.
    
    - Checks if email exists
    - Creates user with MANUAL tracking mode
    - Returns access token (immediate login)
    """
    repo = SQLAlchemyUserRepository(session)
    use_case = RegisterUserUseCase(repo)
    
    dto = RegisterUserDTO(email=request.email, password=request.password)
    
    try:
        user = use_case.execute(dto)
    except ValueError as e:
        # User already exists
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(e)
        )
    except Exception as e:
        # Unexpected error (DB issues etc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Internal server error"
        )

    # Convert to TokenResponse (Immediate Login)
    access_token = security.create_access_token(email=user.email)
    
    return TokenResponse(
        access_token=access_token,
        token_type="bearer"
    )

from fastapi.security import OAuth2PasswordRequestForm
from app.application.dto.auth_dto import RegisterUserDTO, LoginUserDTO
from app.application.use_cases.auth.login_user import LoginUserUseCase
from app.presentation.api.v1.schemas.auth_schema import UserLoginRequest


@router.post("/token", response_model=TokenResponse)
async def login_form(
    form_data: Annotated[OAuth2PasswordRequestForm, Depends()],
    session: Session = Depends(get_session)
) -> TokenResponse:
    """
    OAuth2 form login — required for Swagger UI auth and iOS URLSession form encoding.
    Accepts: application/x-www-form-urlencoded  (username + password).
    """
    repo = SQLAlchemyUserRepository(session)
    use_case = LoginUserUseCase(repo)
    dto = LoginUserDTO(email=form_data.username, password=form_data.password)
    user = use_case.execute(dto)
    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return TokenResponse(access_token=security.create_access_token(email=user.email))


@router.post("/login", response_model=TokenResponse)
async def login_json(
    request: UserLoginRequest,
    session: Session = Depends(get_session)
) -> TokenResponse:
    """
    JSON login — preferred endpoint for mobile clients.
    Accepts: application/json  { "email": "...", "password": "..." }
    """
    repo = SQLAlchemyUserRepository(session)
    use_case = LoginUserUseCase(repo)
    dto = LoginUserDTO(email=request.email, password=request.password)
    user = use_case.execute(dto)
    if not user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return TokenResponse(access_token=security.create_access_token(email=user.email))
