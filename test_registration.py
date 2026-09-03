from fastapi.testclient import TestClient
from unittest.mock import MagicMock
from app.main import app
from app.core.database import get_session
from app.infrastructure.persistence.user_model import UserModel

def test_register_user_endpoint():
    # Mock DB Session
    mock_session = MagicMock()
    
    # Mock DB Query result (User not found initially)
    mock_exec_result = MagicMock()
    mock_exec_result.first.return_value = None 
    mock_session.exec.return_value = mock_exec_result

    # Override dependency
    app.dependency_overrides[get_session] = lambda: mock_session

    client = TestClient(app)

    payload = {
        "email": "newuser@example.com",
        "password": "StrongPassword123"
    }

    print("\n--- Testing Registration Endpoint ---")
    response = client.post("/api/v1/auth/register", json=payload)

    print(f"Status Code: {response.status_code}")
    print(f"Response: {response.json()}")

    assert response.status_code == 201
    data = response.json()
    assert "access_token" in data
    assert data["token_type"] == "bearer"
    
    # Verify DB interaction
    # Expect: 1 select (check email), 1 add (save user), 1 commit, 1 refresh
    assert mock_session.add.called
    assert mock_session.commit.called
    print("✅ Registration successful and verified")

if __name__ == "__main__":
    test_register_user_endpoint()
