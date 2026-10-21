"""Personal plan: pure maths, service/chat orchestration against in-memory SQLite, endpoints."""
from datetime import date, timedelta
from decimal import Decimal
from unittest.mock import MagicMock

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine

from app.application.services.plan_service import NoActiveBudget, PlanService
from app.application.use_cases.plan.build_plan import build_plan
from app.infrastructure.persistence.budget_model import BudgetModel
from app.infrastructure.persistence.transaction_model import (
    BudgetCategoryEnum, TransactionModel, TransactionTypeEnum,
)
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.repositories.sqlalchemy_budget_repo import SQLAlchemyBudgetRepository
from app.infrastructure.repositories.sqlalchemy_plan_repo import SQLAlchemyPlanRepository
from app.infrastructure.repositories.sqlalchemy_transaction_repo import SQLAlchemyTransactionRepository
from app.main import app
from app.presentation.api.dependencies import get_current_user, get_plan_service

D = Decimal
TODAY = date(2026, 9, 10)
START, END = date(2026, 9, 1), date(2026, 9, 30)


def _plan(**kw):
    base = dict(income=D("30000"), currency="UAH", obligations=[], goals=[],
                flexible_spent=D("0"), today=TODAY, period_start=START, period_end=END)
    base.update(kw)
    return build_plan(**base)


class TestBuildPlan:
    def test_no_obligations_no_goals_whole_income_is_daily_pool(self):
        p = _plan()
        assert p["daily_pool"] == 30000.0
        assert p["days_left"] == 21
        assert p["daily_allowance"] == pytest.approx(30000 / 21, abs=0.01)
        assert p["status"] == "ON_TRACK"

    def test_obligations_are_reserved_first(self):
        p = _plan(obligations=[(1, "Rent", D("12000")), (2, "Utilities", D("3000"))])
        assert p["obligations_total"] == 15000.0
        assert p["daily_pool"] == 15000.0

    def test_goal_with_deadline_gets_monthly_share(self):
        goal = {"id": 1, "name": "Vacation", "target": D("30000"), "saved": D("0"),
                "deadline": TODAY + timedelta(days=int(30.44 * 5))}
        p = _plan(goals=[goal])
        g = p["goals"][0]
        assert g["monthly_contribution"] == pytest.approx(6000, abs=20)
        assert g["feasible"] is True
        assert p["daily_pool"] == pytest.approx(30000 - g["monthly_contribution"], abs=0.01)

    def test_saved_amount_reduces_requirement(self):
        goal = {"id": 1, "name": "Trip", "target": D("10000"), "saved": D("10000"),
                "deadline": TODAY + timedelta(days=90)}
        assert _plan(goals=[goal])["goals"][0]["monthly_contribution"] == 0.0

    def test_unrealistic_goal_is_scaled_down_and_flagged(self):
        goal = {"id": 1, "name": "Car", "target": D("600000"), "saved": D("0"),
                "deadline": TODAY + timedelta(days=60)}
        p = _plan(income=D("30000"), goals=[goal])
        g = p["goals"][0]
        assert g["feasible"] is False
        assert g["monthly_contribution"] == pytest.approx(21000, abs=0.01)  # 70% of free income
        assert p["daily_pool"] == pytest.approx(9000, abs=0.01)             # living reserve kept
        assert g["achievable_by"] > g["deadline"]
        assert p["status"] == "GOALS_TOO_AGGRESSIVE"

    def test_goal_without_deadline_gets_open_share(self):
        goal = {"id": 1, "name": "Safety net", "target": D("100000"), "saved": D("0"), "deadline": None}
        assert _plan(goals=[goal])["goals"][0]["monthly_contribution"] == 6000.0  # 20% of 30000

    def test_overspent_floors_daily_at_zero(self):
        p = _plan(flexible_spent=D("40000"))
        assert p["daily_allowance"] == 0.0
        assert p["remaining_pool"] == -10000.0
        assert p["status"] == "OVERSPENT"

    def test_obligations_exceed_income(self):
        p = _plan(obligations=[(1, "Rent", D("35000"))])
        assert p["status"] == "OBLIGATIONS_EXCEED_INCOME"
        assert p["daily_allowance"] == 0.0

    def test_last_day_has_one_day_left(self):
        assert _plan(today=END)["days_left"] == 1


# ------------------------------------------------------------------ service

class FakeAI:
    def __init__(self, actions=None, reply=None):
        self.actions, self.reply = actions or [], reply

    def extract_plan_actions(self, message, plan):
        return {"actions": self.actions}

    def narrate_plan(self, message, plan, applied, rejected):
        return self.reply


@pytest.fixture
def session():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    SQLModel.metadata.create_all(engine)
    with Session(engine) as s:
        s.add(UserModel(id=1, email="a@b.c", password_hash="h", tracking_mode="MANUAL"))
        today = date.today()
        s.add(BudgetModel(
            user_id=1, monthly_income=D("30000"), needs_allocated=D("15000"),
            wants_allocated=D("9000"), savings_allocated=D("6000"),
            period_start_date=today.replace(day=1), period_end_date=today + timedelta(days=40),
        ))
        s.commit()
        yield s


def _service(session, ai):
    return PlanService(SQLAlchemyPlanRepository(session), SQLAlchemyBudgetRepository(session),
                       SQLAlchemyTransactionRepository(session), ai)


class TestPlanService:
    def test_no_budget_raises(self, session):
        svc = _service(session, FakeAI())
        with pytest.raises(NoActiveBudget):
            svc.get_plan(user_id=999)

    def test_chat_applies_obligation_and_goal_and_recomputes(self, session):
        ai = FakeAI(actions=[
            {"type": "add_obligation", "name": "Rent", "amount": 10000},
            {"type": "add_goal", "name": "Vacation", "target_amount": 20000,
             "deadline": (date.today() + timedelta(days=100)).isoformat()},
        ], reply="ok")
        out = _service(session, ai).chat(1, "rent 10000, vacation 20000 in 100 days")
        assert out["reply"] == "ok"
        assert [a["type"] for a in out["applied"]] == ["add_obligation", "add_goal"]
        assert out["plan"]["obligations_total"] == 10000.0
        assert out["plan"]["goals"][0]["monthly_contribution"] > 0
        assert out["plan"]["daily_pool"] < 20000

    def test_bad_actions_are_rejected_not_applied(self, session):
        ai = FakeAI(actions=[
            {"type": "add_obligation", "name": "X", "amount": -5},
            {"type": "add_goal", "name": "Past", "target_amount": 100, "deadline": "2000-01-01"},
            {"type": "remove_goal", "name": "ghost"},
            {"type": "drop_database"},
        ], reply="r")
        svc = _service(session, ai)
        out = svc.chat(1, "x")
        assert out["applied"] == []
        assert svc.plan_repo.list_obligations(1) == []
        assert svc.plan_repo.list_goals(1) == []

    def test_fallback_reply_without_ai_text(self, session):
        out = _service(session, FakeAI(reply=None)).chat(1, "Скільки можна витрачати?")
        assert "на день" in out["reply"]

    def test_ai_failure_does_not_break_chat(self, session):
        ai = MagicMock()
        ai.extract_plan_actions.side_effect = RuntimeError("boom")
        ai.narrate_plan.side_effect = RuntimeError("boom")
        out = _service(session, ai).chat(1, "how much per day")
        assert "per day" in out["reply"]

    def test_contribute_and_remove(self, session):
        svc = _service(session, FakeAI())
        g = svc.add_goal(1, "Laptop", 50000, None)
        assert svc.contribute(1, g.id, 1500).saved_amount == D("1500.00")
        assert svc.contribute(1, 12345, 10) is None
        assert svc.plan_repo.delete_goal(g.id, 1) is True

    def test_obligation_payments_are_not_counted_as_everyday_spending(self, session):
        svc = _service(session, FakeAI())
        svc.add_obligation(1, "Rent", 10000)
        today = date.today()
        for desc, amt in (("Rent for September", -10000), ("Coffee", -100)):
            session.add(TransactionModel(
                user_id=1, amount=D(amt), description=desc, category=BudgetCategoryEnum.NEEDS,
                transaction_type=TransactionTypeEnum.EXPENSE, transaction_date=today))
        session.commit()
        plan = svc.get_plan(1)
        assert plan["spent_flexible"] == 100.0
        assert plan["top_expenses"][0]["description"] == "coffee"

    def test_users_are_isolated(self, session):
        svc = _service(session, FakeAI())
        svc.add_obligation(1, "Rent", 10000)
        assert svc.plan_repo.list_obligations(2) == []
        assert svc.plan_repo.delete_obligation(1, 2) is False


# ---------------------------------------------------------------- endpoints

client = TestClient(app)


@pytest.fixture
def authed():
    async def _user():
        return UserModel(id=1, email="t@e.c", password_hash="h", tracking_mode="MANUAL")
    app.dependency_overrides[get_current_user] = _user
    yield
    app.dependency_overrides.clear()


def test_endpoints_404_without_budget(authed, session):
    svc = _service(session, FakeAI())
    app.dependency_overrides[get_plan_service] = lambda: svc
    # user 1 exists with a budget in this fixture; use a user without one
    async def other():
        return UserModel(id=2, email="o@e.c", password_hash="h", tracking_mode="MANUAL")
    app.dependency_overrides[get_current_user] = other
    assert client.get("/api/v1/plan/").status_code == 404
    assert client.post("/api/v1/plan/chat", json={"message": "hi"}).status_code == 404


def test_endpoints_full_flow(authed, session):
    svc = _service(session, FakeAI(reply="hello"))
    app.dependency_overrides[get_plan_service] = lambda: svc
    r = client.post("/api/v1/plan/obligations", json={"name": "Rent", "amount": 9000})
    assert r.status_code == 201 and r.json()["obligations_total"] == 9000.0
    oid = r.json()["obligations"][0]["id"]
    r = client.post("/api/v1/plan/goals", json={"name": "Trip", "target_amount": 12000})
    assert r.status_code == 201 and r.json()["goals"][0]["monthly_contribution"] > 0
    gid = r.json()["goals"][0]["id"]
    assert client.post(f"/api/v1/plan/goals/{gid}/contribute", json={"amount": 500}).json()["goals"][0]["saved_amount"] == 500.0
    assert client.post("/api/v1/plan/chat", json={"message": "hi"}).json()["reply"] == "hello"
    assert client.delete(f"/api/v1/plan/obligations/{oid}").status_code == 204
    assert client.delete(f"/api/v1/plan/goals/{gid}").status_code == 204
    assert client.delete(f"/api/v1/plan/goals/{gid}").status_code == 404


def test_goal_in_past_rejected(authed, session):
    app.dependency_overrides[get_plan_service] = lambda: _service(session, FakeAI())
    r = client.post("/api/v1/plan/goals", json={"name": "Old", "target_amount": 100, "deadline": "2000-01-01"})
    assert r.status_code == 422
