"""Plan chat targeting, production config and Unit of Work edge cases."""
import re
from datetime import date, timedelta
from decimal import Decimal
from pathlib import Path

import pytest
from pydantic import ValidationError
from sqlmodel import Session, select

from api_support import memory_engine, month_bounds, seed_budget, seed_user
from fakes import FakeAI
from plan_support import make_plan_stack
from test_money_and_budgets import _Notifier, bank_item, stored_transactions, tx_service
from app.application.dto.transaction_dto import CreateTransactionDTO, UpdateTransactionDTO
from app.application.use_cases.plan.action_guard import has_evidence, item_named
from app.application.use_cases.plan.rule_parser import parse_message
from app.core.config import Settings
from app.core.database import get_session
from app.infrastructure.persistence.plan_model import GoalModel
from app.infrastructure.persistence.unit_of_work import SQLAlchemyUnitOfWork
from app.main import app

D = Decimal


@pytest.fixture
def db():
    engine = memory_engine()
    with Session(engine) as session:
        app.dependency_overrides[get_session] = lambda: session
        yield session
    app.dependency_overrides = {}
    engine.dispose()


def _seeded(db, goals=(), obligations=()):
    seed_user(db)
    seed_budget(db)
    setup = make_plan_stack(db, FakeAI(actions=[], reply="ok"))
    for name in goals:
        setup.add_goal(1, name, 1000, None, 0)
    for name in obligations:
        setup.add_obligation(1, name, 300)
    db.commit()
    return setup


def _rogue(db, actions):
    return make_plan_stack(db, FakeAI(actions=actions, reply="ok"))


# A removal targets the item named in full

def test_removing_a_car_loan_does_not_remove_the_goal_car(db):
    """"видали кредит за машину" removes only the obligation."""
    plans = _seeded(db, goals=["Машина"], obligations=["Кредит за машину"])
    out = _rogue(db, [{"type": "remove_obligation", "name": "Кредит за машину"},
                      {"type": "remove_goal", "name": "Машина"}]).chat(1, "видали кредит за машину")
    assert out["applied"] == [{"type": "remove_obligation", "name": "Кредит за машину"}]
    assert [g.name for g in plans.list_goals(1)] == ["Машина"]
    assert plans.list_obligations(1) == []


def test_the_dream_car_is_removed_not_the_car(db):
    """"видали машину мрії" removes only "Машина мрії"."""
    plans = _seeded(db, goals=["Машина", "Машина мрії"])
    out = _rogue(db, [{"type": "remove_goal", "name": "Машина"}]).chat(1, "видали машину мрії")
    assert out["applied"] == [{"type": "remove_goal", "name": "Машина мрії"}]
    assert [g.name for g in plans.list_goals(1)] == ["Машина"]


def test_a_contribution_goes_to_the_goal_the_user_named(db):
    plans = _seeded(db, goals=["Машина", "Машина мрії"])
    out = _rogue(db, [{"type": "contribute_goal", "name": "Машина", "amount": 500}]).chat(
        1, "відклав 500 на машину мрії")
    assert out["applied"] == [{"type": "contribute_goal", "name": "Машина мрії", "amount": 500.0}]
    saved = {g.name: g.saved_amount for g in plans.list_goals(1)}
    assert saved == {"Машина": D("0"), "Машина мрії": D("500")}


def test_both_named_on_their_own_both_apply(db):
    """The shorter name also stands alone in the message: both edits are what the user asked for."""
    plans = _seeded(db, goals=["Машина"], obligations=["Кредит за машину"])
    out = _rogue(db, [{"type": "remove_obligation", "name": "Кредит за машину"},
                      {"type": "remove_goal", "name": "Машина"}]).chat(1, "видали кредит за машину і ціль машина")
    assert {a["name"] for a in out["applied"]} == {"Кредит за машину", "Машина"}
    assert plans.list_goals(1) == [] and plans.list_obligations(1) == []


def test_the_plain_goal_still_works_next_to_a_longer_one(db):
    plans = _seeded(db, goals=["Машина", "Машина мрії"])
    out = _rogue(db, [{"type": "remove_goal", "name": "Машина"}]).chat(1, "видали ціль машина")
    assert out["applied"] == [{"type": "remove_goal", "name": "Машина"}]
    assert [g.name for g in plans.list_goals(1)] == ["Машина мрії"]


def test_two_longer_names_compete_so_nothing_is_touched():
    class Item:
        def __init__(self, name):
            self.name = name
    car, dream, loan = Item("Машина"), Item("Машина мрії"), Item("Машина мрії кредит")
    assert item_named(car, [car, dream, loan], "видали машину мрії кредит") is loan
    other = Item("Машина тата")
    assert item_named(car, [car, dream, other], "видали машину мрії і машину тата") is None
    assert item_named(car, [car, dream, other], "видали машину мрії тата") is None
    assert item_named(car, [car, dream], "відклав 500 на машину і 300 на машину мрії") is car   # named on its own


# Public keys are refused in production

BASE = dict(db_user="u", db_pass="p", db_name="n", cors_origins=["https://app.example.com"])
GOOD_SECRET = "k" * 40
GOOD_FERNET = "M3n0aG7ZbXl9n5bHq1F2c3VYb2p1c3RhdGVzdDEyMzQ="


def _settings(**overrides) -> Settings:
    return Settings(_env_file=None, **{**BASE, "secret_key": GOOD_SECRET, "encryption_key": GOOD_FERNET,
                                       "environment": "production", **overrides})


def _ci_values(name: str) -> set[str]:
    ci = Path(__file__).resolve().parents[2] / ".github" / "workflows" / "backend.yml"
    return {v.strip().strip('"') for v in re.findall(rf"^\s*{name}:\s*(\S+)\s*$", ci.read_text(), re.MULTILINE)}


@pytest.fixture(autouse=False)
def clean_env(monkeypatch):
    for name in ("DEBUG", "SQL_ECHO", "ENVIRONMENT", "CORS_ORIGINS", "SECRET_KEY", "ENCRYPTION_KEY"):
        monkeypatch.delenv(name, raising=False)


def test_the_ci_keys_of_the_workflow_are_found():
    assert _ci_values("SECRET_KEY") and _ci_values("ENCRYPTION_KEY")


@pytest.mark.parametrize("secret", sorted(_ci_values("SECRET_KEY")) + [
    "your_secret_key_here_use_openssl_rand_hex_32", "YOUR-SECRET-KEY-GOES-HERE-0123456789abcdef"])
def test_production_refuses_a_public_secret_key(clean_env, secret):
    """The CI key and the old placeholder must be rejected."""
    assert len(secret) >= 32
    with pytest.raises(ValidationError, match="SECRET_KEY"):
        _settings(secret_key=secret)


@pytest.mark.parametrize("key", sorted(_ci_values("ENCRYPTION_KEY")))
def test_production_refuses_the_public_ci_fernet_key(clean_env, key):
    with pytest.raises(ValidationError, match="ENCRYPTION_KEY"):
        _settings(encryption_key=key)


def test_outside_production_the_ci_keys_still_work(clean_env):
    secret, key = sorted(_ci_values("SECRET_KEY"))[0], sorted(_ci_values("ENCRYPTION_KEY"))[0]
    assert _settings(environment="ci", secret_key=secret, encryption_key=key).secret_key == secret
    assert _settings().secret_key == GOOD_SECRET     # a real random key is accepted


# Everyday word forms

@pytest.mark.parametrize("message", ["нетфлікс 250 щомісяця", "нетфлікс 250 щомісячно"])
def test_monthly_in_any_form_backs_an_obligation(message):
    assert has_evidence({"type": "add_obligation", "name": "Netflix", "amount": 250}, message)


@pytest.mark.parametrize("message", ["відклала 2000 на машину", "поклала 2000 на машину", "відклав 2000 на машину"])
def test_the_offline_parser_hears_a_contribution_in_either_gender(message):
    assert parse_message(message, ["Машина"], date(2026, 11, 13)) == [
        {"type": "contribute_goal", "name": "Машина", "amount": 2000.0}]


# Unit of Work and plan chat edge cases

def test_release_inside_a_transaction_keeps_its_work():
    """release() inside a transaction keeps staged work."""
    engine = memory_engine()
    with Session(engine) as session:
        uow = SQLAlchemyUnitOfWork(session)
        with uow.transaction():
            session.add(GoalModel(user_id=1, name="X", target_amount=D("10"), saved_amount=D("0")))
            session.flush()
            uow.release()
    with Session(engine) as session:
        assert [g.name for g in session.exec(select(GoalModel)).all()] == ["X"]


def test_f3_moving_a_big_expense_into_this_period_pushes_80_percent(db):
    """F3: _swap keeps the earlier version only if its date is in the range."""
    seed_user(db)
    seed_budget(db, income="10000", needs="5000", wants="3000", savings="2000")
    notifier = _Notifier()
    service = tx_service(db, notifier)
    start, _ = month_bounds()
    saved = service.create_transaction(1, CreateTransactionDTO(amount=8500, description="Laptop", category="WANTS",
                                                               transaction_date=start - timedelta(days=3)))
    assert "80% of your budget used" not in [t for t, _ in notifier.sent]
    service.update_transaction(saved.id, 1, UpdateTransactionDTO(transaction_date=start))
    assert "80% of your budget used" in [t for t, _ in notifier.sent]


def test_a_partial_name_from_the_model_does_not_reach_a_goal_with_more_words(db):
    """A contribution reaches only the goal named in full."""
    seed_user(db)
    seed_budget(db)
    db.add(GoalModel(user_id=1, name="Нова машина", target_amount=D("200000"), saved_amount=D("0")))
    db.commit()
    out = _rogue(db, [{"type": "contribute_goal", "name": "машина", "amount": 2000}]).chat(1, "відклав 2000 на машину")
    assert out["applied"] == []
    assert db.exec(select(GoalModel)).one().saved_amount == D("0")


def test_z3_a_malformed_bank_item_does_not_stop_the_batch(db):
    """Z3: DomainValidationError of one item (here: above MAX_AMOUNT) is skipped, the rest is imported."""
    seed_user(db)
    result = tx_service(db).import_bank_items(1, [bank_item("a", kopecks=-1000),
                                                  bank_item("huge", kopecks=-10**13),
                                                  bank_item("b", kopecks=-2000)])
    assert result == {"synced": 2, "skipped": 1}
    assert [t.mono_transaction_id for t in stored_transactions(db)] == ["a", "b"]


# W1 (a second retry within the window still gets a pair) lives in test_sessions.py with the clock fixture:
# test_qa17_w1_a_second_retry_within_the_window_still_gets_a_pair.
