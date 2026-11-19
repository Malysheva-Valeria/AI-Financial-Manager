from datetime import date, timedelta
from decimal import Decimal
from fastapi import FastAPI
from fastapi.testclient import TestClient
# Create a test app instance
app = FastAPI()

# The suite never reads the developer's .env (tests/conftest.py sets what it needs).
from app.presentation.api.v1.endpoints.transactions import router as transactions_router  # noqa: E402
app.include_router(transactions_router, prefix="/transactions")

# Import dependencies to override
from app.presentation.api.dependencies import get_current_user, get_transaction_service  # noqa: E402
from app.infrastructure.persistence.user_model import UserModel  # noqa: E402
from app.application.dto.page import Page  # noqa: E402
from app.domain.entities import Transaction  # noqa: E402
from app.domain.value_objects import BudgetCategory, TransactionSource, TransactionType  # noqa: E402

# Mock user for dependency injection
test_user = UserModel(id=1, email="test@example.com", password_hash="x" * 60)

def mock_get_current_user() -> UserModel:
    return test_user

def _make_transaction(**overrides) -> Transaction:
    fields = dict(
        id=1, user_id=1, transaction_type=TransactionType.EXPENSE, amount=Decimal("500"), currency="UAH",
        source=TransactionSource.MANUAL, category=BudgetCategory.NEEDS, description="Test Data",
        transaction_date=date.today(), is_ai_categorized=False,
    )
    fields.update(overrides)
    return Transaction(**fields)


class MockService:
    def create_transaction(self, user_id, dto):
        return _make_transaction(
            user_id=user_id,
            transaction_type=TransactionType.parse(dto.transaction_type),
            amount=dto.amount,
            category=BudgetCategory.parse(dto.category, default=BudgetCategory.WANTS),
            description=dto.description,
            transaction_date=dto.transaction_date or date.today(),
            is_ai_categorized=not bool(dto.category),
        )

    def get_user_transactions(self, user_id, page=1, per_page=20, start=None, end=None, category=None):
        all_items = [
            _make_transaction(id=1, user_id=user_id),
            _make_transaction(id=2, user_id=999, description="Secret"),
        ]
        start = (page - 1) * per_page
        return Page(items=all_items[start:start + per_page], total=len(all_items), page=page, per_page=per_page)

    def get_transaction_by_id(self, transaction_id, user_id):
        if transaction_id == 1:
            return _make_transaction(id=1, user_id=user_id)
        return None

    def update_transaction(self, transaction_id, user_id, dto):
        return _make_transaction(
            id=transaction_id,
            user_id=user_id,
            amount=dto.amount if dto.amount is not None else Decimal("500"),
            description=dto.description,
            category=BudgetCategory.parse(dto.category, default=BudgetCategory.NEEDS),
        )

    def delete_transaction(self, transaction_id, user_id):
        return True

def mock_get_transaction_service() -> MockService:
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
    # category was omitted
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

def test_create_transaction_amount_over_column_limit_is_422_not_500():
    # NUMERIC(10, 2) upper bound
    response = client.post(
        "/transactions/",
        json={
            "type": "EXPENSE",
            "amount": 1_000_000_000,
            "description": "Too big",
            "category": "WANTS",
            "transaction_date": str(date.today())
        }
    )
    assert response.status_code == 422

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
    # Another user's transaction looks like a missing one (404).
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


def test_list_transactions_rejects_reversed_date_range():
    response = client.get("/transactions/?start_date=2026-10-31&end_date=2026-10-01")
    assert response.status_code == 422


def test_create_transaction_passes_idempotency_key():
    captured = {}

    class Spy(MockService):
        def create_transaction(self, user_id, dto):
            captured["key"] = dto.idempotency_key
            return super().create_transaction(user_id, dto)

    app.dependency_overrides[get_transaction_service] = lambda: Spy()
    try:
        response = client.post(
            "/transactions/",
            json={"amount": 10, "description": "x", "type": "EXPENSE", "category": "NEEDS"},
            headers={"Idempotency-Key": "abcd-1234-efgh"},
        )
    finally:
        app.dependency_overrides[get_transaction_service] = mock_get_transaction_service
    assert response.status_code == 201
    assert captured["key"] == "abcd-1234-efgh"


def test_idempotency_key_must_be_well_formed():
    response = client.post(
        "/transactions/",
        json={"amount": 10, "description": "x", "type": "EXPENSE", "category": "NEEDS"},
        headers={"Idempotency-Key": "bad key!"},
    )
    assert response.status_code == 422


def test_list_transactions_rejects_an_unknown_category():
    assert client.get("/transactions/?category=FOOD").status_code == 422


def test_list_transactions_passes_the_category_filter_through():
    seen = {}

    class Spy(MockService):
        def get_user_transactions(self, user_id, page=1, per_page=20, start=None, end=None, category=None):
            seen["category"] = category
            return super().get_user_transactions(user_id, page, per_page, start, end)

    app.dependency_overrides[get_transaction_service] = lambda: Spy()
    try:
        assert client.get("/transactions/?category=wants").status_code == 200
    finally:
        app.dependency_overrides.pop(get_transaction_service, None)
    assert seen["category"].value == "WANTS"


def test_create_transaction_with_a_negative_amount_is_stored_as_a_size():
    captured = {}

    class Spy(MockService):
        def create_transaction(self, user_id, dto):
            captured["dto"] = dto
            return _make_transaction(amount=Decimal("-1500"), transaction_type=TransactionType.EXPENSE)

    app.dependency_overrides[get_transaction_service] = lambda: Spy()
    try:
        r = client.post("/transactions/", json={"type": "EXPENSE", "amount": -1500, "category": "NEEDS"})
    finally:
        app.dependency_overrides[get_transaction_service] = mock_get_transaction_service
    assert r.status_code == 201
    assert r.json()["amount"] == 1500.0   # the response never shows a minus: the type tells it is an expense
