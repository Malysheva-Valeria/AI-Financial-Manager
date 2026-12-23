"""Irregular income: the plan uses money actually received and stretches it to the next expected payment."""
from datetime import date, timedelta
from decimal import Decimal
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient
from sqlmodel import Session

from api_support import memory_engine, seed_budget, seed_user
from app.application.use_cases.plan.irregular_income import (
    carried_over, income_rhythm, received, stretch_allowance,
)
from app.core.database import get_session
from app.domain.value_objects.transaction_type import TransactionType
from app.main import app

client = TestClient(app)
D = Decimal
TODAY = date(2026, 12, 19)


def tx(kind, amount, day):
    return SimpleNamespace(transaction_type=kind, amount=D(amount), transaction_date=day)


def income(amount, day):
    return tx(TransactionType.INCOME, amount, day)


def expense(amount, day):
    return tx(TransactionType.EXPENSE, amount, day)


# ---------------------------------------------------------------- pure rules

def test_received_counts_only_income():
    assert received([income(500, TODAY), expense(200, TODAY), income(300, TODAY)]) == D(800)


def test_carry_over_is_what_was_left_and_never_negative():
    assert carried_over([income(1000, TODAY), expense(700, TODAY)]) == D(300)
    assert carried_over([income(100, TODAY), expense(700, TODAY)]) == D(0)


def test_no_rhythm_until_three_payments():
    assert income_rhythm([income(500, TODAY - timedelta(days=7)), income(500, TODAY)], TODAY) is None


def test_rhythm_from_the_median_gap_and_amount():
    days = [TODAY - timedelta(days=d) for d in (20, 13, 6)]
    rhythm = income_rhythm([income(500, days[0]), income(400, days[1]), income(600, days[2])], TODAY)
    assert rhythm["interval_days"] == 7
    assert rhythm["typical_amount"] == 500
    assert rhythm["next_expected"] == (TODAY + timedelta(days=1)).isoformat()
    assert rhythm["overdue"] is False


def test_two_payments_on_one_day_count_as_one():
    days = [TODAY - timedelta(days=d) for d in (14, 14, 7, 0)]
    rhythm = income_rhythm([income(250, d) for d in days], TODAY)
    assert rhythm["interval_days"] == 7 and rhythm["typical_amount"] == 250


def test_allowance_lasts_until_the_next_payment():
    plan = {"days_left": 12, "remaining_pool": 600.0}
    stretch_allowance(plan, {"next_expected": (TODAY + timedelta(days=3)).isoformat(), "overdue": False}, TODAY)
    assert plan["allowance_days"] == 3 and plan["daily_allowance"] == 200.0


def test_late_payment_falls_back_to_the_period_end():
    plan = {"days_left": 12, "remaining_pool": 600.0}
    stretch_allowance(plan, {"next_expected": TODAY.isoformat(), "overdue": True}, TODAY)
    assert plan["allowance_days"] == 12 and plan["daily_allowance"] == 50.0


def test_next_payment_after_the_period_end_is_capped_by_it():
    plan = {"days_left": 2, "remaining_pool": 100.0}
    stretch_allowance(plan, {"next_expected": (TODAY + timedelta(days=9)).isoformat(), "overdue": False}, TODAY)
    assert plan["allowance_days"] == 2


# ------------------------------------------------------------------- the API

@pytest.fixture
def db():
    engine = memory_engine()
    with Session(engine) as session:
        app.dependency_overrides[get_session] = lambda: session
        yield session
    app.dependency_overrides = {}
    engine.dispose()


def make_user(db, mode):
    headers = seed_user(db, income_mode=mode)
    seed_budget(db, income="30000")
    return headers


def plan(auth):
    r = client.get("/api/v1/plan/", headers=auth)
    assert r.status_code == 200, r.text
    return r.json()


def add_income(auth, amount, description="Батьки"):
    r = client.post("/api/v1/transactions/", headers=auth, json={
        "type": "INCOME", "amount": amount, "category": "SAVINGS", "description": description})
    assert r.status_code == 201, r.text


def test_monthly_mode_plans_with_the_budget_income(db):
    p = plan(make_user(db, "MONTHLY"))
    assert p["income_mode"] == "MONTHLY" and p["income"] == 30000
    assert p["received_this_period"] is None


def test_irregular_mode_waits_for_money(db):
    p = plan(make_user(db, "IRREGULAR"))
    assert p["income"] == 0 and p["status"] == "WAITING_FOR_INCOME" and p["daily_allowance"] == 0


def test_irregular_mode_plans_with_money_received(db):
    auth = make_user(db, "IRREGULAR")
    add_income(auth, 500)
    add_income(auth, 300)
    p = plan(auth)
    assert p["received_this_period"] == 800 and p["income"] == 800
    assert p["status"] == "ON_TRACK"
    assert p["daily_allowance"] == pytest.approx(800 / p["allowance_days"], abs=0.01)


def test_the_chat_records_money_received(db):
    auth = make_user(db, "IRREGULAR")
    r = client.post("/api/v1/plan/chat", headers=auth, json={"message": "батьки дали 500"})
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["applied"][0]["type"] == "log_income" and body["applied"][0]["amount"] == 500
    assert body["plan"]["received_this_period"] == 500


def test_a_hypothetical_payment_is_not_recorded(db):
    auth = make_user(db, "IRREGULAR")
    r = client.post("/api/v1/plan/chat", headers=auth, json={"message": "якщо мама дасть 500, чи можу купити кросівки за 400?"})
    assert r.json()["applied"] == []


def test_money_received_and_a_question_in_one_message(db):
    auth = make_user(db, "IRREGULAR")
    r = client.post("/api/v1/plan/chat", headers=auth, json={"message": "мама дала 500, чи можу купити кросівки за 400?"})
    body = r.json()
    assert [a["type"] for a in body["applied"]] == ["log_income"]
    assert "400" in body["reply"]


def test_the_mode_is_a_user_setting(db):
    auth = make_user(db, "MONTHLY")
    r = client.put("/api/v1/users/me/settings", headers=auth, json={"income_mode": "irregular"})
    assert r.status_code == 200 and r.json()["income_mode"] == "IRREGULAR"
    assert plan(auth)["income_mode"] == "IRREGULAR"
    bad = client.put("/api/v1/users/me/settings", headers=auth, json={"income_mode": "WEEKLY"})
    assert bad.status_code == 422
