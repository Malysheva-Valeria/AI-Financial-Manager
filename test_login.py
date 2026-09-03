from fastapi.testclient import TestClient
from unittest.mock import MagicMock
from app.main import app
from app.core.database import get_session
from app.infrastructure.persistence.user_model import UserModel
from app.core import security

def test_login_endpoint():
    # Mock DB Session
    mock_session = MagicMock()
    
    # Mock User
    password = "StrongPassword123"
    hashed_password = security.hash_password(password)
    mock_user = UserModel(email="user@example.com", password_hash=hashed_password)
    
    # Mock DB Query result
    mock_exec_result = MagicMock()
    mock_exec_result.first.return_value = mock_user
    mock_session.exec.return_value = mock_exec_result

    # Override dependency
    app.dependency_overrides[get_session] = lambda: mock_session

    client = TestClient(app)

    print("\n--- Testing Login Endpoint ---")
    
    # 1. Success Case
    payload = {
        "username": "user@example.com",
        "password": password
    }
    response = client.post("/api/v1/auth/token", data=payload)

    print(f"Success Case Status: {response.status_code}")
    if response.status_code != 200:
        print(f"Response: {response.json()}")

    assert response.status_code == 200
    data = response.json()
    assert "access_token" in data
    assert data["token_type"] == "bearer"
    print("✅ Login Success Verified")

    # 2. Invalid Password
    payload_bad_pass = {
        "username": "user@example.com",
        "password": "WrongPassword"
    }
    response = client.post("/api/v1/auth/token", data=payload_bad_pass)
    print(f"Bad Password Status: {response.status_code}")
    assert response.status_code == 401
    print("✅ Invalid Password Rejected")

    # 3. Invalid User (Mock returns None)
    mock_session.exec.return_value.first.return_value = None
    response = client.post("/api/v1/auth/token", data=payload)
    print(f"Unknown User Status: {response.status_code}")
    assert response.status_code == 401
    print("✅ Unknown User Rejected")

if __name__ == "__main__":
    test_login_endpoint()
