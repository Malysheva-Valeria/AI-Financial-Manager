"""get_current_user: a valid access token of an existing user, with the current token version, and nothing else."""
import pytest
from fastapi import HTTPException
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine

from app.application.use_cases.auth.session_tokens import SessionTokens
from app.infrastructure.persistence.unit_of_work import SQLAlchemyUnitOfWork
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.repositories.sqlalchemy_refresh_token_repo import SQLAlchemyRefreshTokenRepository
from app.infrastructure.repositories.sqlalchemy_user_repo import SQLAlchemyUserRepository
from app.infrastructure.security.jwt_handler import JwtTokenService
from app.presentation.api.dependencies import get_current_user

security = JwtTokenService()   # issues and reads the tokens the API accepts


@pytest.fixture
def sessions():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    SQLModel.metadata.create_all(engine)
    with Session(engine) as session:
        session.add(UserModel(id=1, email="test@example.com", password_hash="x" * 60))
        session.commit()
        yield SessionTokens(SQLAlchemyUserRepository(session), SQLAlchemyRefreshTokenRepository(session), security,
                            SQLAlchemyUnitOfWork(session))


def test_get_current_user_valid_token(sessions):
    user = get_current_user(token=security.create_access_token(1), sessions=sessions)
    assert user.email == "test@example.com" and user.id == 1


@pytest.mark.parametrize("token", ["invalid_token", ""])
def test_get_current_user_invalid_token(sessions, token):
    with pytest.raises(HTTPException) as exc:
        get_current_user(token=token, sessions=sessions)
    assert exc.value.status_code == 401


def test_get_current_user_user_not_found(sessions):
    with pytest.raises(HTTPException) as exc:
        get_current_user(token=security.create_access_token(999), sessions=sessions)
    assert exc.value.status_code == 401


def test_refresh_token_is_not_accepted_as_an_access_token(sessions):
    with pytest.raises(HTTPException) as exc:
        get_current_user(token=security.create_refresh_token(1).token, sessions=sessions)
    assert exc.value.status_code == 401


def test_a_token_of_an_older_version_is_refused(sessions):
    with pytest.raises(HTTPException) as exc:
        get_current_user(token=security.create_access_token(1, version=5), sessions=sessions)
    assert exc.value.status_code == 401
