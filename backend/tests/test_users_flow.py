import pytest
from fastapi.testclient import TestClient
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine

from app.main import app
from app.core.database import get_session
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.security.jwt_handler import JwtTokenService

security = JwtTokenService()   # issues and reads the tokens the API accepts


client = TestClient(app)


@pytest.fixture
def db():
    """A real (in-memory) database: the tests check behaviour, not which session methods were called."""
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    SQLModel.metadata.create_all(engine)
    with Session(engine) as session:
        app.dependency_overrides[get_session] = lambda: session
        yield session
    app.dependency_overrides = {}


def _seed(db, email: str) -> dict:
    db.add(UserModel(id=1, email=email, password_hash="x" * 60, tracking_mode="MANUAL"))
    db.commit()
    return {"Authorization": f"Bearer {security.create_access_token(1)}"}


def test_get_user_profile_success(db):
    headers = _seed(db, "profile@example.com")

    response = client.get("/api/v1/users/me", headers=headers)

    assert response.status_code == 200
    data = response.json()
    assert data["email"] == "profile@example.com"
    assert data["tracking_mode"] == "MANUAL"
    assert "password_hash" not in data
    assert "mono_token" not in data
    assert "token_version" not in data


def test_get_user_profile_unauthorized():
    response = client.get("/api/v1/users/me")

    assert response.status_code == 401
    assert response.json()["detail"] == "Not authenticated"


def test_get_user_profile_invalid_token(db):
    response = client.get("/api/v1/users/me", headers={"Authorization": "Bearer invalid_token"})

    assert response.status_code == 401


def test_delete_account_success(db):
    headers = _seed(db, "delete-me@example.com")

    response = client.delete("/api/v1/users/me", headers=headers)

    assert response.status_code == 204
    db.expire_all()
    assert db.get(UserModel, 1) is None
    assert client.get("/api/v1/users/me", headers=headers).status_code == 401


def test_delete_account_unauthorized():
    response = client.delete("/api/v1/users/me")

    assert response.status_code == 401
