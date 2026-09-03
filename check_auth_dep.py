import sys
import os
import asyncio
from unittest.mock import MagicMock

# Add backend directory to path
sys.path.append(os.path.join(os.getcwd(), 'backend'))

try:
    from app.presentation.api.dependencies import get_current_user
    from app.core import security
    from app.infrastructure.persistence.user_model import UserModel
    from fastapi import HTTPException
except ImportError as e:
    print(f"Import Error: {e}")
    sys.exit(1)

async def test_dependency():
    print("\n--- Testing Auth Dependency ---")
    
    # 1. Setup Mock Repo
    mock_repo = MagicMock()
    test_email = "test@example.com"
    test_user = UserModel(email=test_email, password_hash="hash")
    
    # Configure mock to return user when called with test_email
    mock_repo.get_by_email.side_effect = lambda email: test_user if email == test_email else None
    
    # 2. Create Valid Token
    valid_token = security.create_access_token(email=test_email)
    print(f"Generated Token: {valid_token[:20]}...")
    
    # 3. Test Success Case
    try:
        user = await get_current_user(token=valid_token, user_repo=mock_repo)
        print(f"✅ Success: Retrieved user {user.email}")
        assert user.email == test_email
    except Exception as e:
        print(f"❌ Failed Success Case: {e}")

    # 4. Test Invalid Token
    try:
        await get_current_user(token="invalid_token", user_repo=mock_repo)
        print("❌ Invalid token accepted (Should fail)")
    except HTTPException as e:
        print(f"✅ Invalid token rejected: {e.status_code} {e.detail}")
    except Exception as e:
        print(f"❌ Unexpected error for invalid token: {type(e)}")

    # 5. Test User Not Found (Valid Token but User deleted)
    unknown_email_token = security.create_access_token(email="unknown@example.com")
    try:
        await get_current_user(token=unknown_email_token, user_repo=mock_repo)
        print("❌ Unknown user accepted (Should fail)")
    except HTTPException as e:
        print(f"✅ Unknown user rejected: {e.status_code} {e.detail}")

if __name__ == "__main__":
    asyncio.run(test_dependency())
