import pytest
from datetime import datetime
from uuid import uuid4
from pydantic import ValidationError
from app.presentation.api.v1.schemas.auth_schema import UserRegisterRequest, UserLoginRequest, TokenResponse, UserResponse

def test_user_register_request_valid():
    request = UserRegisterRequest(email=" Test@Example.com ", password="Password1")
    assert request.email == "test@example.com"
    assert request.password == "Password1"

def test_user_register_request_invalid_email():
    with pytest.raises(ValidationError):
        UserRegisterRequest(email="invalid-email", password="Password1")

def test_user_register_request_short_password():
    with pytest.raises(ValidationError):
        UserRegisterRequest(email="test@example.com", password="Short1")

def test_user_register_request_password_no_digit():
    with pytest.raises(ValidationError):
        UserRegisterRequest(email="test@example.com", password="PasswordNoDigit")

def test_user_register_request_password_no_upper():
    with pytest.raises(ValidationError):
        UserRegisterRequest(email="test@example.com", password="password1")

def test_user_login_request_normalization():
    request = UserLoginRequest(email=" Login@Example.com ", password="AnyPassword")
    assert request.email == "login@example.com"

def test_token_response():
    response = TokenResponse(access_token="test_token")
    assert response.access_token == "test_token"
    assert response.token_type == "bearer"

def test_user_response():
    resp = UserResponse(
        id=1,
        email="user@example.com",
        tracking_mode="auto",
        created_at=datetime.now()
    )
    assert resp.email == "user@example.com"
