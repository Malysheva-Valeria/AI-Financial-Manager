import pytest
import pytest_asyncio
from unittest.mock import MagicMock, AsyncMock
import unittest.mock
from fastapi.testclient import TestClient
from app.main import app
from app.core.database import get_session
from app.infrastructure.persistence.user_model import UserModel, TrackingModeEnum
from app.core import security
from app.infrastructure.external.monobank_gateway import MonobankGateway
from cryptography.fernet import Fernet
from app.core.config import settings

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
def mock_session():
    mock = MagicMock()
    app.dependency_overrides[get_session] = lambda: mock
    yield mock
    app.dependency_overrides = {}

def test_update_to_auto_valid_token(mock_session):
    # Setup User (MANUAL)
    user = UserModel(id=1, email="test@test.com", password_hash="hash", tracking_mode="MANUAL")
    mock_session.exec.return_value.first.return_value = user
    mock_session.refresh.side_effect = lambda x: x # Mock refresh
    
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
        
        # Verify Encryption (User object should have updated token)
        # Note: In a real integration test with DB, we'd query the DB. 
        # Here we check the user object passed to mocks or session.
        assert user.mono_token is not None
        assert user.mono_token != "valid_token_123" # Should be encrypted
        assert user.tracking_mode == "AUTO_MONO"

def test_update_to_auto_invalid_token(mock_session):
    # Setup User (MANUAL)
    user = UserModel(id=1, email="test@test.com", password_hash="hash", tracking_mode="MANUAL")
    mock_session.exec.return_value.first.return_value = user
    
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
        assert user.tracking_mode == "MANUAL"

def test_update_to_manual_clears_token(mock_session):
    # Setup User (AUTO)
    user = UserModel(id=1, email="test@test.com", password_hash="hash", tracking_mode="AUTO_MONO", mono_token="encrypted_blob")
    mock_session.exec.return_value.first.return_value = user
    mock_session.refresh.side_effect = lambda x: x
    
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
    
    assert user.mono_token is None
    assert user.tracking_mode == "MANUAL"
