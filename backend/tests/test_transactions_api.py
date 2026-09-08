from datetime import date, datetime, timedelta
from fastapi import FastAPI
from fastapi.testclient import TestClient
import os
from dotenv import load_dotenv

# Load env vars from repo root
load_dotenv(os.path.join(os.path.dirname(__file__), '..', '..', '.env'))

# Create a test app instance
app = FastAPI()

# Import our router (must come after load_dotenv above, since app.core.config
# reads env vars at import time)
from app.presentation.api.v1.endpoints.transactions import router as transactions_router  # noqa: E402
app.include_router(transactions_router, prefix="/transactions")

# Import dependencies to override
from app.presentation.api.dependencies import get_current_user, get_transaction_service  # noqa: E402
from app.infrastructure.persistence.user_model import UserModel  # noqa: E402

# Mock user for dependency injection
test_user = UserModel(id=1, email="test@example.com", password_hash="x" * 60)

async def mock_get_current_user() -> UserModel:
    return test_user

def _make_transaction_dict(**overrides) -> dict:
    base = {
        "id": "mock-txn-1",
        "user_id": "1",
        "type": "EXPENSE",
        "amount": 500.0,
        "currency": "UAH",
        "source": "MANUAL",
        "category": "Groceries",
        "description": "Test Data",
        "transaction_date": str(date.today()),
        "created_at": datetime.now().isoformat(),
        "updated_at": datetime.now().isoformat(),
        "is_ai_categorized": False,
    }
    base.update(overrides)
    return base

class MockService:
    async def create_transaction(self, user_id, transaction_data):
        return _make_transaction_dict(
            id="mock-txn-1",
            user_id=str(user_id),
            type=transaction_data.get("transaction_type", "EXPENSE"),
            amount=transaction_data["amount"],
            category=transaction_data.get("category") or "Mocked Category",
            description=transaction_data.get("description"),
            transaction_date=str(transaction_data.get("transaction_date") or date.today()),
            is_ai_categorized=not bool(transaction_data.get("category")),
        )

    async def get_user_transactions(self, user_id, page=1, per_page=20):
        all_items = [
            _make_transaction_dict(id="mock-txn-1", user_id=str(user_id)),
            _make_transaction_dict(id="mock-txn-all-others", user_id="other-user", description="Secret"),
        ]
        total = len(all_items)
        start = (page - 1) * per_page
        return {
            "items": all_items[start:start + per_page],
            "total": total,
            "page": page,
            "per_page": per_page,
            "total_pages": max(1, -(-total // per_page)),
        }

    async def get_transaction_by_id(self, transaction_id, user_id):
        if transaction_id == 1:
            return _make_transaction_dict(id="1", user_id=str(user_id))
        return None

    async def update_transaction(self, transaction_id, user_id, update_data):
        return _make_transaction_dict(
            id=str(transaction_id),
            user_id=str(user_id),
            amount=update_data.get("amount", 500.0),
            description=update_data.get("description"),
            category=update_data.get("category", "Groceries"),
        )

    async def delete_transaction(self, transaction_id, user_id):
        return True

async def mock_get_transaction_service() -> MockService:
    return MockService()

# Override dependencies
app.dependency_overrides[get_current_user] = mock_get_current_user
app.dependency_overrides[get_transaction_service] = mock_get_transaction_service

client = TestClient(app)

def test_create_transaction_success():
    response = client.post(
        "/transactions/",
        json={
            "type": "EXPENSE",
            "amount": 100.50,
            "description": "Dinner",
            "category": "Food",
            "transaction_date": str(date.today())
        }
    )
    assert response.status_code == 201
    data = response.json()
    assert data["amount"] == 100.50
    assert not data["is_ai_categorized"]

def test_create_transaction_no_category_triggers_ai_flag():
    response = client.post(
        "/transactions/",
        json={
            "type": "EXPENSE",
            "amount": 1500.00,
            "description": "New Tires",
            "transaction_date": str(date.today())
        }
    )
    assert response.status_code == 201
    data = response.json()
    # The flag should be true because category was omitted
    assert data["is_ai_categorized"]

def test_create_transaction_zero_amount_fails():
    response = client.post(
        "/transactions/",
        json={
            "type": "EXPENSE",
            "amount": 0,
            "description": "Freebie",
            "category": "Food",
            "transaction_date": str(date.today())
        }
    )
    assert response.status_code == 422 # Unprocessable Entity due to Pydantic

def test_create_transaction_future_date_fails():
    future_date = date.today() + timedelta(days=2)
    response = client.post(
        "/transactions/",
        json={
            "type": "EXPENSE",
            "amount": 100,
            "description": "Future",
            "category": "Food",
            "transaction_date": str(future_date)
        }
    )
    assert response.status_code == 422

def test_get_transactions_pagination():
    response = client.get("/transactions/?page=1&per_page=1")
    assert response.status_code == 200
    data = response.json()
    assert "items" in data
    assert data["total"] == 2 # Our mock returns 2
    assert data["page"] == 1
    assert data["per_page"] == 1
    # Items length should be 1 because of per_page limit slicing
    assert len(data["items"]) == 1

def test_get_transaction_not_found_for_other_user():
    # The mocked service only recognizes id 1; anything else is a miss
    # (the real service filters by user_id in the query, so another user's
    # transaction looks identical to a nonexistent one — 404, not 403).
    response = client.get("/transactions/2")
    assert response.status_code == 404

def test_update_transaction():
    response = client.put(
        "/transactions/1",
            json={
            "type": "EXPENSE",
            "amount": 999.00,
            "description": "Expensive Dinner",
            "category": "Food",
            "transaction_date": str(date.today())
        }
    )
    assert response.status_code == 200
    data = response.json()
    assert data["amount"] == 999.00

def test_delete_transaction():
    response = client.delete("/transactions/1")
    assert response.status_code == 204
