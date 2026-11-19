"""Use cases and the user service, exercised against in-memory fakes of the domain ports."""
import asyncio
from datetime import date
from decimal import Decimal
from unittest.mock import AsyncMock, MagicMock

import pytest
from fakes import FakeAI, NullUnitOfWork

from app.application.dto.auth_dto import TrackingModeUpdateDTO
from app.application.dto.budget_dto import CreateBudgetDTO
from app.application.dto.transaction_dto import CreateTransactionDTO, UpdateTransactionDTO
from app.application.services.user_service import UserService
from app.application.use_cases.advisor.generate_advice import GenerateAdviceUseCase
from app.application.use_cases.budget.create_budget import CreateBudgetUseCase
from app.application.use_cases.transactions.categorize_transaction import CategorizeTransactionUseCase
from app.application.use_cases.transactions.create_transaction import CreateTransactionUseCase
from app.application.use_cases.transactions.update_transaction import UpdateTransactionUseCase
from app.domain.entities import User
from app.domain.interfaces.repositories import IBudgetRepository, ITransactionRepository
from app.domain.value_objects import BudgetCategory, TrackingMode
from app.shared.helpers import today


class MemoryTransactions(ITransactionRepository):
    def __init__(self):
        self.rows = {}

    def add(self, transaction):
        transaction.id = len(self.rows) + 1
        self.rows[transaction.id] = transaction
        return transaction

    def get_by_id(self, transaction_id, user_id):
        t = self.rows.get(transaction_id)
        return t if t and t.user_id == user_id else None

    def update(self, transaction):
        self.rows[transaction.id] = transaction
        return transaction

    def get_by_user(self, user_id): ...
    def get_by_user_page(self, user_id, offset, limit, start=None, end=None, category=None): ...
    def count_by_user(self, user_id, start=None, end=None, category=None): ...
    def get_by_user_between(self, user_id, start, end): ...
    def delete(self, transaction_id, user_id): ...
    def get_by_idempotency_key(self, user_id, key): ...
    def get_by_mono_transaction_id(self, mono_id): ...
    def mono_transaction_exists(self, mono_id): ...


class MemoryBudgets(IBudgetRepository):
    def add(self, budget):
        budget.id = 1
        return budget

    def get_current(self, user_id): ...
    def get_by_id(self, budget_id, user_id): ...
    def update(self, budget): ...
    def list_by_user(self, user_id):
        return []


class AI(FakeAI):
    def __init__(self, category=None, fail=False):
        super().__init__()
        self.category, self.fail = category, fail

    def predict_category(self, description, amount):
        if self.fail:
            raise RuntimeError("model down")
        return self.category


class TestCategorize:
    def test_uses_the_ai_prediction(self):
        assert CategorizeTransactionUseCase(AI("wants")).execute("Cinema", 200) == (BudgetCategory.WANTS, True)

    def test_falls_back_to_needs_when_the_ai_has_no_answer_or_fails(self):
        assert CategorizeTransactionUseCase(AI(None)).execute("?", 1) == (BudgetCategory.NEEDS, False)
        assert CategorizeTransactionUseCase(AI(fail=True)).execute("?", 1) == (BudgetCategory.NEEDS, False)


class TestCreateAndUpdateTransaction:
    def test_create_builds_a_valid_entity_from_the_dto(self):
        repo = MemoryTransactions()
        dto = CreateTransactionDTO(amount=-250.5, description="Market", category="wants", source="CASH_MANUAL")
        tx = CreateTransactionUseCase(repo).execute(7, dto)
        assert (tx.user_id, tx.amount, tx.category) == (7, Decimal("250.5"), BudgetCategory.WANTS)
        assert tx.payment_method == "CASH" and tx.transaction_date == today() and tx.id == 1

    def test_create_rejects_a_zero_amount(self):
        with pytest.raises(ValueError):
            CreateTransactionUseCase(MemoryTransactions()).execute(1, CreateTransactionDTO(amount=0, description="x"))

    def test_update_applies_edits_and_keeps_unknown_category_unchanged(self):
        repo = MemoryTransactions()
        tx = CreateTransactionUseCase(repo).execute(1, CreateTransactionDTO(amount=-10, description="Tea"))
        saved = UpdateTransactionUseCase(repo).execute(tx.id, 1, UpdateTransactionDTO(description="Green tea", category="???"))
        assert saved.description == "Green tea" and saved.category == BudgetCategory.NEEDS

    def test_update_of_someone_elses_transaction_returns_none(self):
        repo = MemoryTransactions()
        tx = CreateTransactionUseCase(repo).execute(1, CreateTransactionDTO(amount=-10, description="Tea"))
        assert UpdateTransactionUseCase(repo).execute(tx.id, 2, UpdateTransactionDTO(description="x")) is None


def test_create_budget_splits_income_50_30_20():
    dto = CreateBudgetDTO(Decimal("10000"), "uah", date(2026, 10, 1), date(2026, 10, 31))
    budget = CreateBudgetUseCase(MemoryBudgets()).execute(1, dto)
    assert (budget.needs_allocated, budget.wants_allocated, budget.savings_allocated) == (
        Decimal("5000.00"), Decimal("3000.00"), Decimal("2000.00"))
    assert budget.currency == "UAH"


class TestGenerateAdvice:
    def test_wraps_the_answer_with_the_daily_limit(self):
        result = GenerateAdviceUseCase(FakeAI()).execute("Can I?", {"safe_to_spend_daily": 120.0, "currency": "UAH"})
        assert result == {"advice": "advice", "safe_to_spend_daily": 120.0, "currency": "UAH"}

    def test_without_a_budget(self):
        assert GenerateAdviceUseCase(FakeAI()).execute("Help", None)["safe_to_spend_daily"] is None


class TestUserService:
    def _service(self):
        users, tokens = MagicMock(), MagicMock()
        users.update.side_effect = lambda u: u
        return UserService(users, tokens, MagicMock(), MagicMock(), uow=NullUnitOfWork()), users, tokens

    def test_device_tokens_are_normalised(self):
        service, _, tokens = self._service()
        service.register_device(1, "ABCDEF", "en")
        tokens.upsert.assert_called_once_with(1, "abcdef", "en")
        service.unregister_device(1, "ABCDEF")
        tokens.delete.assert_called_once_with("abcdef", 1)

    def test_switching_to_manual_clears_the_bank_connection(self):
        service, users, _ = self._service()
        user = User(email="a@b.c", password_hash="x" * 60, tracking_mode=TrackingMode.AUTO_MONO,
                    mono_token="enc", mono_account_id="acc", webhook_hash="b" * 40)
        saved = asyncio.run(service.update_tracking_mode(user, TrackingModeUpdateDTO(tracking_mode="MANUAL")))
        assert saved.tracking_mode is TrackingMode.MANUAL and saved.mono_token is None and saved.mono_account_id is None
        assert saved.webhook_hash is None   # the old webhook address is dead

    def test_delete_account_goes_through_the_repository(self):
        service, users, _ = self._service()
        service.delete_account(User(id=5, email="a@b.c", password_hash="x" * 60))
        users.delete.assert_called_once_with(5)


@pytest.fixture(autouse=True)
def _no_real_bank_calls(monkeypatch):
    # UserService is built with mocks here; make sure nothing in this module can reach the network
    monkeypatch.setattr("httpx.AsyncClient.get", AsyncMock(side_effect=AssertionError("network")))
