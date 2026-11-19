import pytest
from unittest.mock import MagicMock
import unittest.mock
from fastapi.testclient import TestClient
from app.main import app
from app.core.database import get_session
from app.infrastructure.security.jwt_handler import JwtTokenService

from app.infrastructure.persistence.user_model import UserModel

security = JwtTokenService()   # issues and reads the tokens the API accepts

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
    
    # Verify DB call (the user row; the session's refresh token is stored too)
    assert mock_session.add.called
    args = next(c[0][0] for c in mock_session.add.call_args_list if isinstance(c[0][0], UserModel))
    assert args.email == payload["email"]
    assert args.tracking_mode == "MANUAL"

def test_register_user_duplicate_email(mock_session):
    # Setup
    mock_exec_result = MagicMock()
    mock_exec_result.first.return_value = UserModel(email="existing@example.com", password_hash="x" * 60)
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
    with unittest.mock.patch('app.infrastructure.security.password_hasher.BcryptPasswordHasher.verify', return_value=True):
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
    mock_user = UserModel(email="user@example.com", password_hash="x" * 60)
    mock_exec_result = MagicMock()
    mock_exec_result.first.return_value = mock_user
    mock_session.exec.return_value = mock_exec_result
    
    # Mock verify_password to return False
    with unittest.mock.patch('app.infrastructure.security.password_hasher.BcryptPasswordHasher.verify', return_value=False):
        payload = {
            "username": "user@example.com",
            "password": "WrongPassword"
        }

        # Execute
        response = client.post("/api/v1/auth/token", data=payload)

        # Verify
        assert response.status_code == 401
        assert response.json()["detail"] == "Incorrect email or password"


# Register/refresh/rotation/logout against a real database: tests/test_sessions.py


def test_refresh_with_garbage_token_rejected(mock_session):
    response = client.post("/api/v1/auth/refresh", json={"refresh_token": "not.a.jwt"})

    assert response.status_code == 401


@pytest.mark.parametrize("endpoint,kwargs", [
    ("/api/v1/auth/login", {"json": {"email": "a@exampleb@example.com.com", "password": "Whatever1"}}),
    ("/api/v1/auth/token", {"data": {"username": "not-an-email", "password": "Whatever1"}}),
])
def test_login_malformed_email_is_401_not_500(mock_session, endpoint, kwargs):
    response = client.post(endpoint, **kwargs)
    assert response.status_code == 401
    assert response.json()["detail"] == "Incorrect email or password"


def test_register_is_refused_when_registration_is_closed(mock_session, monkeypatch):
    from app.core.config import settings
    monkeypatch.setattr(settings, "registration_enabled", False)
    response = client.post("/api/v1/auth/register", json={"email": "new@example.com", "password": "Str0ng-Password1"})
    assert response.status_code == 403
    mock_session.add.assert_not_called()


def test_login_attempts_are_limited_per_account(mock_session, monkeypatch):
    from app.core.config import settings
    from app.infrastructure.rate_limit.memory_limiter import SlidingWindowLimiter
    from app.presentation.api.dependencies import get_login_limiter
    monkeypatch.setattr(settings, "login_attempts_per_minute", 3)
    limiter = SlidingWindowLimiter()
    app.dependency_overrides[get_login_limiter] = lambda: limiter
    exec_result = MagicMock()
    exec_result.first.return_value = None
    mock_session.exec.return_value = exec_result
    codes = [client.post("/api/v1/auth/login", json={"email": "victim@example.com", "password": "Wrong-pass1"}).status_code
             for _ in range(4)]
    other = client.post("/api/v1/auth/login", json={"email": "other@example.com", "password": "Wrong-pass1"}).status_code
    assert codes == [401, 401, 401, 429]
    assert other == 401   # another account is not affected
