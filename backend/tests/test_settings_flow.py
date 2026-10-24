import pytest
from unittest.mock import AsyncMock
import unittest.mock
from fastapi.testclient import TestClient
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine
from app.main import app
from app.core.database import get_session
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.security.jwt_handler import JwtTokenService

from app.infrastructure.external.monobank_gateway import MonobankGateway
from cryptography.fernet import Fernet
from app.core.config import settings

security = JwtTokenService()   # issues and reads the tokens the API accepts

client = TestClient(app)

@pytest.fixture(scope="module", autouse=True)
def mock_encryption_key():
    # Allow overwriting settings
    key = Fernet.generate_key().decode()
    # Pydantic settings are mutable
    original_key = settings.encryption_key
    settings.encryption_key = key
    yield
    settings.encryption_key = original_key

@pytest.fixture
def db():
    """In-memory database wired into the API; tests assert on what was persisted."""
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    SQLModel.metadata.create_all(engine)
    with Session(engine) as session:
        app.dependency_overrides[get_session] = lambda: session
        yield session
    app.dependency_overrides = {}


def _seed_user(db, **fields) -> UserModel:
    user = UserModel(id=1, email="test@test.com", password_hash="x" * 60, **fields)
    db.add(user)
    db.commit()
    return user


def _stored_user(db) -> UserModel:
    db.expire_all()
    return db.get(UserModel, 1)


def test_update_to_auto_valid_token(db):
    _seed_user(db, tracking_mode="MANUAL")
    
    token = security.create_access_token(email="test@test.com")
    headers = {"Authorization": f"Bearer {token}"}
    
    payload = {
        "tracking_mode": "AUTO_MONO",
        "mono_token": "valid_token_123"
    }
    
    # Mock Gateway.validate_token via patching
    # Since UseCase instantiates Gateway internally in the endpoint, we need to patch the class method
    with unittest.mock.patch.object(MonobankGateway, 'validate_token', new_callable=AsyncMock) as mock_validate:
        mock_validate.return_value = True
        
        # Execute
        response = client.put("/api/v1/users/me/settings", json=payload, headers=headers)
        
        # Verify
        assert response.status_code == 200
        data = response.json()
        assert data["tracking_mode"] == "AUTO_MONO"
        
        # Verify the persisted user: token stored encrypted, mode switched
        user = _stored_user(db)
        assert user.mono_token is not None
        assert user.mono_token != "valid_token_123" # Should be encrypted
        assert user.tracking_mode == "AUTO_MONO"

def test_update_to_auto_invalid_token(db):
    _seed_user(db, tracking_mode="MANUAL")

    token = security.create_access_token(email="test@test.com")
    headers = {"Authorization": f"Bearer {token}"}
    
    payload = {
        "tracking_mode": "AUTO_MONO",
        "mono_token": "invalid_token"
    }
    
    with unittest.mock.patch.object(MonobankGateway, 'validate_token', new_callable=AsyncMock) as mock_validate:
        mock_validate.return_value = False
        
        # Execute
        response = client.put("/api/v1/users/me/settings", json=payload, headers=headers)
        
        # Verify
        assert response.status_code == 400
        assert response.json()["detail"] == "Invalid Monobank token"
        assert _stored_user(db).tracking_mode == "MANUAL"

def test_update_to_manual_clears_token(db):
    _seed_user(db, tracking_mode="AUTO_MONO", mono_token="encrypted_blob")
    
    token = security.create_access_token(email="test@test.com")
    headers = {"Authorization": f"Bearer {token}"}
    
    payload = {
        "tracking_mode": "MANUAL"
    }
    
    # Execute
    response = client.put("/api/v1/users/me/settings", json=payload, headers=headers)
    
    # Verify
    assert response.status_code == 200
    data = response.json()
    assert data["tracking_mode"] == "MANUAL"
    
    user = _stored_user(db)
    assert user.mono_token is None
    assert user.tracking_mode == "MANUAL"


def test_cash_reminder_is_saved_and_returned(db):
    _seed_user(db, tracking_mode="MANUAL")
    headers = {"Authorization": f"Bearer {security.create_access_token(email='test@test.com')}"}

    response = client.put("/api/v1/users/me/settings", json={"cash_reminder_enabled": True}, headers=headers)

    assert response.status_code == 200
    assert response.json()["cash_reminder_enabled"] is True
    assert response.json()["tracking_mode"] == "MANUAL"
    assert _stored_user(db).cash_reminder_enabled is True
    assert client.get("/api/v1/users/me", headers=headers).json()["cash_reminder_enabled"] is True


def test_tracking_mode_update_keeps_cash_reminder(db):
    _seed_user(db, tracking_mode="MANUAL", cash_reminder_enabled=True)
    headers = {"Authorization": f"Bearer {security.create_access_token(email='test@test.com')}"}

    response = client.put("/api/v1/users/me/settings", json={"tracking_mode": "MANUAL"}, headers=headers)

    assert response.status_code == 200
    assert _stored_user(db).cash_reminder_enabled is True
