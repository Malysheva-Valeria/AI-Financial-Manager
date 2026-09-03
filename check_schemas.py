import sys
import os

# Add backend directory to path to allow importing app modules
sys.path.append(os.path.join(os.getcwd(), 'backend'))

from uuid import uuid4
from datetime import datetime
try:
    from pydantic import ValidationError
except ImportError:
    print("Error: pydantic not found. Make sure you are running in the correct environment.")
    sys.exit(1)

from app.presentation.api.v1.schemas.auth_schema import UserRegisterRequest, UserLoginRequest, TokenResponse, UserResponse

def test_user_register_request():
    print("\n--- Testing UserRegisterRequest ---")
    
    # Test valid data
    try:
        data = UserRegisterRequest(email="  Test@Example.com  ", password="Password1")
        print(f"✅ Valid data accepted. Email normalized: '{data.email}'")
        assert data.email == "test@example.com"
    except ValidationError as e:
        print(f"❌ Valid data failed: {e}")

    # Test invalid email
    try:
        UserRegisterRequest(email="invalid-email", password="Password1")
        print("❌ Invalid email accepted (Should fail)")
    except ValidationError:
        print("✅ Invalid email correctly rejected")

    # Test short password
    try:
        UserRegisterRequest(email="test@example.com", password="Short1")
        print("❌ Short password accepted (Should fail)")
    except ValidationError:
        print("✅ Short password correctly rejected")

    # Test password without digit
    try:
        UserRegisterRequest(email="test@example.com", password="PasswordNoDigit")
        print("❌ Password without digit accepted (Should fail)")
    except ValidationError:
        print("✅ Password without digit correctly rejected")

    # Test password without uppercase
    try:
        UserRegisterRequest(email="test@example.com", password="password1")
        print("❌ Password without uppercase accepted (Should fail)")
    except ValidationError:
        print("✅ Password without uppercase correctly rejected")

def test_user_login_request():
    print("\n--- Testing UserLoginRequest ---")
    
    try:
        data = UserLoginRequest(email="  Login@Example.com ", password="AnyPassword")
        print(f"✅ Valid login data accepted. Email normalized: '{data.email}'")
        assert data.email == "login@example.com"
    except ValidationError as e:
        print(f"❌ Valid login data failed: {e}")

def test_responses():
    print("\n--- Testing Responses ---")
    
    # UserResponse
    try:
        UserResponse(
            id=uuid4(),
            email="user@example.com",
            tracking_mode="auto",
            created_at=datetime.now()
        )
        print("✅ UserResponse instantiated correctly")
    except ValidationError as e:
        print(f"❌ UserResponse failed: {e}")

if __name__ == "__main__":
    test_user_register_request()
    test_user_login_request()
    test_responses()
