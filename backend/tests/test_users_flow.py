import pytest
from unittest.mock import MagicMock
from fastapi.testclient import TestClient
from app.main import app
from app.core.database import get_session
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.security.jwt_handler import JwtTokenService

security = JwtTokenService()   # issues and reads the tokens the API accepts


client = TestClient(app)

@pytest.fixture
def mock_session():
    mock = MagicMock()
    app.dependency_overrides[get_session] = lambda: mock
    yield mock
    app.dependency_overrides = {}

def test_get_user_profile_success(mock_session):
    # Setup - Create a user and a valid token
    test_email = "profile@example.com"
    mock_user = UserModel(
        id=1,
        email=test_email, 
        password_hash="x" * 60,
        tracking_mode="MANUAL"
    )
    
    # Mock Repository get_by_email to return this user
    mock_exec_result = MagicMock()
    mock_exec_result.first.return_value = mock_user
    mock_session.exec.return_value = mock_exec_result
    
    # Create valid token
    token = security.create_access_token(email=test_email)
    headers = {"Authorization": f"Bearer {token}"}
    
    # Execute
    response = client.get("/api/v1/users/me", headers=headers)
    
    # Verify
    assert response.status_code == 200
    data = response.json()
    assert data["email"] == test_email
    assert data["tracking_mode"] == "MANUAL"
    assert "password_hash" not in data
    assert "mono_token" not in data

def test_get_user_profile_unauthorized():
    # Execute without token
    response = client.get("/api/v1/users/me")
    
    # Verify
    assert response.status_code == 401
    assert response.json()["detail"] == "Not authenticated"

def test_get_user_profile_invalid_token(mock_session):
    # Execute with bad token
    headers = {"Authorization": "Bearer invalid_token"}
    response = client.get("/api/v1/users/me", headers=headers)

    # Verify
    assert response.status_code == 401
    # Detail comes from validation exception usually

def test_delete_account_success(mock_session):
    test_email = "delete-me@example.com"
    mock_user = UserModel(
        id=1,
        email=test_email,
        password_hash="x" * 60,
        tracking_mode="MANUAL"
    )

    mock_exec_result = MagicMock()
    mock_exec_result.first.return_value = mock_user
    mock_session.exec.return_value = mock_exec_result
    mock_session.get.return_value = mock_user

    token = security.create_access_token(email=test_email)
    headers = {"Authorization": f"Bearer {token}"}

    response = client.delete("/api/v1/users/me", headers=headers)

    assert response.status_code == 204
    mock_session.delete.assert_called_once_with(mock_user)
    mock_session.commit.assert_called_once()

def test_delete_account_unauthorized():
    response = client.delete("/api/v1/users/me")

    assert response.status_code == 401
