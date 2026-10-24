import pytest
from unittest.mock import MagicMock
from fastapi import HTTPException
from app.presentation.api.dependencies import get_current_user
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.security.jwt_handler import JwtTokenService

security = JwtTokenService()   # issues and reads the tokens the API accepts


@pytest.mark.asyncio
async def test_get_current_user_valid_token():
    # Setup
    test_email = "test@example.com"
    token = security.create_access_token(email=test_email)
    test_user = UserModel(email=test_email, password_hash="x" * 60)
    
    mock_repo = MagicMock()
    mock_repo.get_by_email.return_value = test_user
    
    # Execute
    user = await get_current_user(token=token, user_repo=mock_repo, tokens=security)
    
    # Verify
    assert user.email == test_email
    mock_repo.get_by_email.assert_called_once_with(test_email)

@pytest.mark.asyncio
async def test_get_current_user_invalid_token():
    mock_repo = MagicMock()
    
    with pytest.raises(HTTPException) as exc:
        await get_current_user(token="invalid_token", user_repo=mock_repo, tokens=security)
    
    assert exc.value.status_code == 401

@pytest.mark.asyncio
async def test_get_current_user_user_not_found():
    # Setup
    test_email = "unknown@example.com"
    token = security.create_access_token(email=test_email)
    
    mock_repo = MagicMock()
    mock_repo.get_by_email.return_value = None
    
    # Execute & Verify
    with pytest.raises(HTTPException) as exc:
        await get_current_user(token=token, user_repo=mock_repo, tokens=security)
        
    assert exc.value.status_code == 401
    mock_repo.get_by_email.assert_called_once_with(test_email)


@pytest.mark.asyncio
async def test_refresh_token_is_not_accepted_as_an_access_token():
    mock_repo = MagicMock()
    mock_repo.get_by_email.return_value = UserModel(email="a@b.c", password_hash="x" * 60)

    with pytest.raises(HTTPException) as exc:
        await get_current_user(token=security.create_refresh_token("a@b.c"), user_repo=mock_repo, tokens=security)

    assert exc.value.status_code == 401
    mock_repo.get_by_email.assert_not_called()
