"""Importing Monobank statement items: unit conversion, categories, cash withdrawals, duplicates."""
import asyncio
from datetime import datetime, timezone
from decimal import Decimal
from unittest.mock import AsyncMock, MagicMock

import pytest
from fakes import FakeAI
from sqlmodel import Session, SQLModel, create_engine, select

from app.application.services.transaction_service import TransactionService
from app.infrastructure.persistence.transaction_model import TransactionModel
from app.infrastructure.persistence.unit_of_work import SQLAlchemyUnitOfWork
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.repositories.sqlalchemy_transaction_repo import SQLAlchemyTransactionRepository

TS = int(datetime(2026, 10, 20, 12, 0, tzinfo=timezone.utc).timestamp())


def item(mono_id, amount_kopecks, mcc=5411, description="Silpo"):
    return {"id": mono_id, "amount": amount_kopecks, "mcc": mcc, "description": description,
            "time": TS, "currencyCode": 980}


@pytest.fixture
def env(tmp_path):
    engine = create_engine(f"sqlite:///{tmp_path / 'bank.db'}", connect_args={"check_same_thread": False})
    SQLModel.metadata.create_all(engine)
    with Session(engine) as s:
        s.add(UserModel(id=1, email="a@b.c", password_hash="x" * 60, tracking_mode="AUTO_MONO"))
        s.commit()
    with Session(engine) as session:
        budget = MagicMock()
        budget.update_budget_calculations = AsyncMock()
        service = TransactionService(SQLAlchemyTransactionRepository(session), FakeAI(), budget, MagicMock(),
                                     uow=SQLAlchemyUnitOfWork(session))
        yield service, engine
    engine.dispose()


def rows(engine):
    with Session(engine) as other:
        return list(other.exec(select(TransactionModel).order_by(TransactionModel.id)).all())


def test_expense_is_converted_from_kopecks_and_categorised(env):
    service, engine = env
    out = asyncio.run(service.import_bank_item(1, item("m1", -9500)))
    assert out.amount == Decimal("-95") and out.source.value == "MONOBANK" and out.payment_method == "CARD"
    stored = rows(engine)[0]
    assert (stored.amount, stored.category.value, stored.transaction_date.isoformat()) == (
        Decimal("-95.00"), "NEEDS", "2026-10-20")


def test_incoming_money_is_income_and_savings(env):
    service, engine = env
    asyncio.run(service.import_bank_item(1, item("m2", 2_500_000, mcc=0, description="Salary")))
    row = rows(engine)[0]
    assert (row.transaction_type.value, row.category.value, row.amount) == ("INCOME", "SAVINGS", Decimal("25000.00"))


def test_atm_withdrawal_is_flagged_so_it_is_not_counted_as_spending(env):
    service, engine = env
    asyncio.run(service.import_bank_item(1, item("m3", -300_000, mcc=6011, description="ATM")))
    assert rows(engine)[0].payment_method == "CASH_WITHDRAWAL"


def test_the_same_item_is_imported_once(env):
    service, engine = env
    assert asyncio.run(service.import_bank_item(1, item("dup", -100))) is not None
    assert asyncio.run(service.import_bank_item(1, item("dup", -100))) is None
    assert len(rows(engine)) == 1


def test_batch_reports_synced_and_skipped_and_ignores_items_without_id(env):
    service, engine = env
    result = asyncio.run(service.import_bank_items(1, [item("a", -100), item("b", -200), item("a", -100), {"amount": -5}]))
    assert result == {"synced": 2, "skipped": 2}
    assert len(rows(engine)) == 2


def test_missing_description_gets_a_default(env):
    service, engine = env
    asyncio.run(service.import_bank_item(1, {"id": "x", "amount": -100, "time": TS}))
    assert rows(engine)[0].description == "Monobank transaction"
