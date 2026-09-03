import pytest
from unittest.mock import MagicMock
import unittest.mock
from fastapi.testclient import TestClient
from app.main import app
from app.core.database import get_session
from app.infrastructure.persistence.user_model import UserModel

client = TestClient(app)

@pytest.fixture
def mock_session():
    mock = MagicMock()
    app.dependency_overrides[get_session] = lambda: mock
    yield mock
    app.dependency_overrides = {}

def test_register_user_success(mock_session):
    # Setup
    mock_exec_result = MagicMock()
    mock_exec_result.first.return_value = None # No existing user
    mock_session.exec.return_value = mock_exec_result
    mock_session.add.return_value = None
    
    payload = {
        "email": "newuser@example.com",
        "password": "StrongPassword123"
    }
    
    # Execute
    response = client.post("/api/v1/auth/register", json=payload)
    
    # Verify
    assert response.status_code == 201
    data = response.json()
    assert "access_token" in data
    assert data["token_type"] == "bearer"
    
    # Verify DB call
    assert mock_session.add.called
    args = mock_session.add.call_args[0][0]
    assert isinstance(args, UserModel)
    assert args.email == payload["email"]
    assert args.tracking_mode == "MANUAL"

def test_register_user_duplicate_email(mock_session):
    # Setup
    mock_exec_result = MagicMock()
    mock_exec_result.first.return_value = UserModel(email="existing@example.com", password_hash="hash")
    mock_session.exec.return_value = mock_exec_result
    
    payload = {
        "email": "existing@example.com",
        "password": "StrongPassword123"
    }
    
    # Execute
    response = client.post("/api/v1/auth/register", json=payload)
    
    # Verify
    assert response.status_code == 400
    assert response.json()["detail"] == "User with email existing@example.com already exists"
    assert not mock_session.add.called

def test_login_success(mock_session):
    # Setup
    password = "StrongPassword123"
    hashed_password = "$2b$12$KIXxLV2hFZ8y9z3F4Q5h1.XYZabcdefghijklmnopqrstuvwxyz1234" # Mock hash
    mock_user = UserModel(email="user@example.com", password_hash=hashed_password)
    
    mock_exec_result = MagicMock()
    mock_exec_result.first.return_value = mock_user
    mock_session.exec.return_value = mock_exec_result
    
    # Mock verify_password to return True
    with unittest.mock.patch('app.core.security.verify_password', return_value=True):
        payload = {
            "username": "user@example.com",
            "password": password
        }
        
        # Execute
        response = client.post("/api/v1/auth/token", data=payload)
        
        # Verify
        assert response.status_code == 200
        data = response.json()
        assert "access_token" in data
        assert data["token_type"] == "bearer"

def test_login_invalid_credentials(mock_session):
    # Setup
    mock_user = UserModel(email="user@example.com", password_hash="hash")
    mock_exec_result = MagicMock()
    mock_exec_result.first.return_value = mock_user
    mock_session.exec.return_value = mock_exec_result
    
    # Mock verify_password to return False
    with unittest.mock.patch('app.core.security.verify_password', return_value=False):
        payload = {
            "username": "user@example.com",
            "password": "WrongPassword"
        }
        
        # Execute
        response = client.post("/api/v1/auth/token", data=payload)
        
        # Verify
        assert response.status_code == 401
        assert response.json()["detail"] == "Incorrect email or password"
