"""Personal plan: pure maths, service/chat orchestration against in-memory SQLite, endpoints."""
from datetime import date, timedelta
from decimal import Decimal
from unittest.mock import MagicMock

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine

from fakes import FakeAI
from plan_support import make_plan_stack
from app.application.services.plan_service import NoActiveBudget, PlanService
from app.application.use_cases.plan.build_plan import build_plan
from app.infrastructure.persistence.budget_model import BudgetModel
from app.infrastructure.persistence.unit_of_work import SQLAlchemyUnitOfWork
from app.infrastructure.persistence.transaction_model import TransactionModel
from app.domain.value_objects.budget_category import BudgetCategory
from app.domain.value_objects.transaction_type import TransactionType
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.repositories.sqlalchemy_budget_repo import SQLAlchemyBudgetRepository
from app.infrastructure.repositories.sqlalchemy_plan_repo import SQLAlchemyPlanRepository
from app.infrastructure.repositories.sqlalchemy_transaction_repo import SQLAlchemyTransactionRepository
from app.main import app
from app.presentation.api.dependencies import get_current_user, get_plan_chat_service, get_plan_service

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

@pytest.fixture
def session():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    SQLModel.metadata.create_all(engine)
    with Session(engine) as s:
        s.add(UserModel(id=1, email="a@b.c", password_hash="x" * 60, tracking_mode="MANUAL"))
        today = date.today()
        s.add(BudgetModel(
            user_id=1, monthly_income=D("30000"), needs_allocated=D("15000"),
            wants_allocated=D("9000"), savings_allocated=D("6000"),
            period_start_date=today.replace(day=1), period_end_date=today + timedelta(days=40),
        ))
        s.commit()
        yield s


def _service(session, ai):
    return make_plan_stack(session, ai)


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
        assert not out["reply"].startswith("ok")   # the accountant adds no model sentence to a confirmation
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
                user_id=1, amount=abs(D(amt)), description=desc, category=BudgetCategory.NEEDS,
                transaction_type=TransactionType.EXPENSE, transaction_date=today))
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
        return UserModel(id=1, email="t@e.c", password_hash="x" * 60, tracking_mode="MANUAL")
    app.dependency_overrides[get_current_user] = _user
    yield
    app.dependency_overrides.clear()


def test_endpoints_404_without_budget(authed, session):
    svc = _service(session, FakeAI())
    app.dependency_overrides[get_plan_service] = lambda: svc
    app.dependency_overrides[get_plan_chat_service] = lambda: svc
    # user 1 exists with a budget in this fixture; use a user without one
    async def other():
        return UserModel(id=2, email="o@e.c", password_hash="x" * 60, tracking_mode="MANUAL")
    app.dependency_overrides[get_current_user] = other
    assert client.get("/api/v1/plan/").status_code == 404
    assert client.post("/api/v1/plan/chat", json={"message": "hi"}).status_code == 404


def test_endpoints_full_flow(authed, session):
    svc = _service(session, FakeAI(reply="hello"))
    app.dependency_overrides[get_plan_service] = lambda: svc
    app.dependency_overrides[get_plan_chat_service] = lambda: svc
    r = client.post("/api/v1/plan/obligations", json={"name": "Rent", "amount": 9000})
    assert r.status_code == 201 and r.json()["obligations_total"] == 9000.0
    oid = r.json()["obligations"][0]["id"]
    r = client.post("/api/v1/plan/goals", json={"name": "Trip", "target_amount": 12000})
    assert r.status_code == 201 and r.json()["goals"][0]["monthly_contribution"] > 0
    gid = r.json()["goals"][0]["id"]
    assert client.post(f"/api/v1/plan/goals/{gid}/contribute", json={"amount": 500}).json()["goals"][0]["saved_amount"] == 500.0
    assert client.post("/api/v1/plan/chat", json={"message": "hi"}).json()["reply"].startswith("hello ")
    assert client.delete(f"/api/v1/plan/obligations/{oid}").status_code == 204
    assert client.delete(f"/api/v1/plan/goals/{gid}").status_code == 204
    assert client.delete(f"/api/v1/plan/goals/{gid}").status_code == 404


def test_goal_in_past_rejected(authed, session):
    _stack = _service(session, FakeAI())
    app.dependency_overrides[get_plan_service] = lambda: _stack
    app.dependency_overrides[get_plan_chat_service] = lambda: _stack
    r = client.post("/api/v1/plan/goals", json={"name": "Old", "target_amount": 100, "deadline": "2000-01-01"})
    assert r.status_code == 422


# ------------------------------------------------------------------ forecast

from app.application.use_cases.plan.forecast import (  # noqa: E402
    analyze_history, detect_recurring, forecast_goals, history_window,
)


def _t(amount, ttype, desc, day, cat=BudgetCategory.WANTS):
    return TransactionModel(user_id=1, amount=abs(D(amount)), description=desc, category=cat,
                            transaction_type=ttype, transaction_date=day)


E, INC = TransactionType.EXPENSE, TransactionType.INCOME


class TestForecast:
    def test_history_window_is_three_full_previous_months(self):
        assert history_window(date(2026, 10, 21)) == (date(2026, 7, 1), date(2026, 9, 30))
        assert history_window(date(2026, 2, 5)) == (date(2025, 11, 1), date(2026, 1, 31))

    def test_analyze_history_averages_surplus_and_ignores_savings_transfers(self):
        txs = [
            _t(20000, INC, "salary", date(2026, 8, 5)), _t(-12000, E, "life", date(2026, 8, 6)),
            _t(-3000, E, "to savings", date(2026, 8, 7), BudgetCategory.SAVINGS),
            _t(20000, INC, "salary", date(2026, 9, 5)), _t(-14000, E, "life", date(2026, 9, 6)),
        ]
        h = analyze_history(txs, date(2026, 10, 21))
        assert h["months_analyzed"] == 2
        assert h["avg_monthly_surplus"] == 7000.0

    def test_no_history_returns_none(self):
        assert analyze_history([], date(2026, 10, 21)) is None

    def test_detect_recurring_finds_rent_not_one_offs(self):
        txs = [
            _t(-9000, E, "Rent flat", date(2026, 8, 1)), _t(-9100, E, "Rent flat", date(2026, 9, 1)),
            _t(-500, E, "Cinema", date(2026, 9, 3)),
            _t(-100, E, "Coffee", date(2026, 8, 3)), _t(-900, E, "Coffee", date(2026, 9, 3)),
        ]
        found = detect_recurring(txs, [])
        assert [f["name"] for f in found] == ["rent flat"]
        assert detect_recurring(txs, ["Rent"]) == []

    def _goal(self, remaining, monthly, deadline=None):
        return {"remaining": remaining, "monthly_contribution": monthly, "deadline": deadline,
                "achievable_by": "2027-01-01"}

    def test_realistic_date_from_actual_surplus(self):
        g = self._goal(30000, 5000, "2027-12-31")
        forecast_goals([g], {"avg_monthly_surplus": 6000.0}, date(2026, 10, 21))
        assert g["forecast"]["months_needed"] == 5.0
        assert g["forecast"]["on_pace"] is True
        assert g["forecast"]["planned_date"] == "2027-01-01"

    def test_slow_pace_misses_deadline(self):
        g = self._goal(30000, 5000, "2026-12-31")
        forecast_goals([g], {"avg_monthly_surplus": 1000.0}, date(2026, 10, 21))
        assert g["forecast"]["on_pace"] is False

    def test_negative_surplus_means_no_realistic_date(self):
        g = self._goal(30000, 5000, "2027-12-31")
        forecast_goals([g], {"avg_monthly_surplus": -500.0}, date(2026, 10, 21))
        assert g["forecast"]["realistic_date"] is None
        assert g["forecast"]["on_pace"] is False

    def test_surplus_is_shared_between_goals_pro_rata(self):
        a, b = self._goal(10000, 3000), self._goal(10000, 1000)
        forecast_goals([a, b], {"avg_monthly_surplus": 4000.0}, date(2026, 10, 21))
        assert a["forecast"]["months_needed"] == pytest.approx(3.3, abs=0.1)
        assert b["forecast"]["months_needed"] == pytest.approx(10.0, abs=0.1)

    def test_no_history_gives_no_forecast_but_keeps_plan_date(self):
        g = self._goal(10000, 1000, "2027-12-31")
        forecast_goals([g], None, date(2026, 10, 21))
        assert g["forecast"]["realistic_date"] is None
        assert g["forecast"]["on_pace"] is None

    def test_completed_goal(self):
        g = self._goal(0, 0)
        forecast_goals([g], None, date(2026, 10, 21))
        assert g["forecast"]["months_needed"] == 0.0


def test_plan_includes_forecast_and_suggestions(session):
    svc = _service(session, FakeAI())
    today = date.today()
    prev = (today.replace(day=1) - timedelta(days=1))
    prev2 = (prev.replace(day=1) - timedelta(days=1))
    for d in (prev, prev2):
        session.add(_t(25000, INC, "salary", d.replace(day=5)))
        session.add(_t(-9000, E, "Rent flat", d.replace(day=1)))
        session.add(_t(-6000, E, ("groceries" if d == prev else "taxi"), d.replace(day=10)))
    session.commit()
    svc.add_goal(1, "Trip", 20000, today + timedelta(days=400))
    plan = svc.get_plan(1)
    assert plan["history"]["avg_monthly_surplus"] == 10000.0
    assert plan["goals"][0]["forecast"]["realistic_date"] is not None
    assert [s["name"] for s in plan["suggested_obligations"]] == ["rent flat"]


# ---------------------------------------------------------------------- cash

from app.application.use_cases.plan.cash import period_cash_spent, wallet  # noqa: E402
from app.application.dto.transaction_dto import UpdateTransactionDTO  # noqa: E402
from app.domain.value_objects.payment_method import PaymentMethod  # noqa: E402


def _c(amount, ttype, day, method, desc="x", cat=BudgetCategory.WANTS):
    t = _t(amount, ttype, desc, day, cat)
    t.payment_method = method
    return t


class TestCash:
    def test_withdrawal_is_amortised_over_14_days(self):
        w = _c(-1400, E, date(2026, 9, 1), "CASH_WITHDRAWAL")
        assert period_cash_spent([w], date(2026, 9, 8))["spent"] == D("700")
        assert period_cash_spent([w], date(2026, 9, 30))["spent"] == D("1400")
        assert period_cash_spent([w], date(2026, 9, 1))["spent"] == D("0")

    def test_diligent_logging_wins_over_assumption(self):
        w = _c(-1000, E, date(2026, 9, 1), "CASH_WITHDRAWAL")
        logged = _c(-900, E, date(2026, 9, 2), "CASH")
        assert period_cash_spent([w, logged], date(2026, 9, 3))["spent"] == D("900")

    def test_wallet_on_hand_and_unlogged(self):
        w = _c(-2000, E, date(2026, 9, 1), "CASH_WITHDRAWAL")
        logged = _c(-300, E, date(2026, 9, 5), "CASH")
        got = wallet([w, logged], date(2026, 9, 8))   # assumed 1000, logged 300
        assert got["on_hand"] == D("1000")
        assert got["unlogged"] == D("700")

    def test_cash_income_tops_up_wallet(self):
        inc = _c(500, INC, date(2026, 9, 1), "CASH")
        assert wallet([inc], date(2026, 9, 2))["on_hand"] == D("500")

    def test_resolve_payment_method(self):
        assert PaymentMethod.resolve() is PaymentMethod.CARD
        assert PaymentMethod.resolve(source="CASH_MANUAL") is PaymentMethod.CASH
        assert PaymentMethod.resolve("cash") is PaymentMethod.CASH
        assert PaymentMethod.resolve("bogus", "MONOBANK") is PaymentMethod.CARD

    def test_history_counts_withdrawal_instead_of_double_counting(self):
        txs = [
            _c(20000, INC, date(2026, 9, 5), "CARD"),
            _c(-3000, E, date(2026, 9, 6), "CASH_WITHDRAWAL"),
            _c(-1000, E, date(2026, 9, 7), "CASH"),    # logged part of the withdrawn cash
            _c(-5000, E, date(2026, 9, 8), "CARD"),
        ]
        h = analyze_history(txs, date(2026, 10, 21))
        assert h["avg_monthly_expense"] == 8000.0   # 5000 card + max(1000 logged, 3000 withdrawn)


def test_plan_counts_cash_and_exposes_wallet(session):
    svc = _service(session, FakeAI())
    today = date.today()
    start = today.replace(day=1)
    d = max(start, today - timedelta(days=20))
    session.add(_c(-2800, E, d, "CASH_WITHDRAWAL", "ATM"))
    session.add(_c(-100, E, today, "CASH", "Market", BudgetCategory.NEEDS))
    session.add(_c(-400, E, today, "CARD", "Cafe"))
    session.commit()
    plan = svc.get_plan(1)
    cash = plan["cash"]
    assert cash["withdrawn_this_period"] == 2800.0
    assert cash["logged_this_period"] == 100.0
    assert cash["unlogged_this_period"] > 0
    assert plan["spent_flexible"] >= 400 + 100   # ATM itself is not double-counted as full spend
    assert plan["spent_flexible"] <= 400 + 2800
    assert cash["on_hand"] == pytest.approx(2800 - max(100, 2800 * min((today - d).days / 14, 1)), abs=0.01)


def test_chat_can_log_cash_expense(session):
    ai = FakeAI(actions=[{"type": "log_cash_expense", "description": "Market", "amount": 250, "category": "NEEDS"}], reply="ok")
    svc = _service(session, ai)
    out = svc.chat(1, "купив на ринку за 250 готівкою")
    assert out["applied"][0]["type"] == "log_cash_expense"
    assert out["plan"]["cash"]["logged_this_period"] == 250.0


from app.application.services.transaction_service import TransactionService  # noqa: E402


def test_bank_imported_transaction_keeps_amount_and_date(session):
    repo = SQLAlchemyTransactionRepository(session)
    t = _c(-100, E, date(2026, 9, 1), "CARD", "Shop")
    t.mono_transaction_id = "abc"
    session.add(t)
    session.commit()
    svc = TransactionService(repo, MagicMock(), MagicMock(), MagicMock(), uow=SQLAlchemyUnitOfWork(session))
    out = svc.update_transaction(
        t.id, 1, UpdateTransactionDTO(amount=5, description="Renamed", category="NEEDS",
                                      transaction_date=date(2026, 9, 9)))
    assert out.amount == Decimal("100") and out.transaction_date == date(2026, 9, 1)
    assert out.description == "Renamed" and out.category == BudgetCategory.NEEDS


# ------------------------------------------------------------ offline parser

from app.application.use_cases.plan.rule_parser import parse_message  # noqa: E402


class TestRuleParser:
    TODAY = date(2026, 10, 21)

    def parse(self, text, goals=()):
        return parse_message(text, list(goals), self.TODAY)

    def test_obligation_uk(self):
        a = self.parse("Додай обов'язковий платіж інтернет 300 грн на місяць")
        assert a == [{"type": "add_obligation", "name": "Інтернет", "amount": 300.0}]

    def test_obligation_en_with_spaced_amount(self):
        a = self.parse("add rent 12 000 per month")
        assert a[0]["type"] == "add_obligation" and a[0]["amount"] == 12000.0

    def test_goal_with_months(self):
        a = self.parse("ціль відпустка 30000 за 5 місяців")
        assert a[0]["type"] == "add_goal" and a[0]["name"] == "Відпустка" and a[0]["target_amount"] == 30000.0
        assert a[0]["deadline"] == (self.TODAY + timedelta(days=152)).isoformat()

    def test_goal_with_iso_date(self):
        a = self.parse("goal laptop 50000 by 2027-03-01")
        assert a[0]["deadline"] == "2027-03-01"

    def test_cash_expense(self):
        a = self.parse("купив на ринку за 250 готівкою")
        assert a[0]["type"] == "log_cash_expense" and a[0]["amount"] == 250.0 and a[0]["category"] == "NEEDS"

    def test_contribute_matches_existing_goal_despite_case_ending(self):
        a = self.parse("відклав 2000 на відпустку", goals=["Відпустка"])
        assert a == [{"type": "contribute_goal", "name": "Відпустка", "amount": 2000.0}]
        assert self.parse("відклав 2000 на машину", goals=["Відпустка"]) == []

    def test_one_message_with_two_intents_gives_two_actions(self):
        a = self.parse("платіж інтернет 300 і хочу відкласти 15000 на відпустку за 150 днів")
        assert a == [
            {"type": "add_obligation", "name": "Інтернет", "amount": 300.0},
            {"type": "add_goal", "name": "Відпустку", "target_amount": 15000.0,
             "deadline": (self.TODAY + timedelta(days=150)).isoformat()},
        ]

    def test_clauses_can_be_separated_by_semicolons_commas_and_english_and(self):
        assert [x["name"] for x in self.parse("rent 12 000; internet 300")] == ["Rent", "Internet"]
        assert [x["name"] for x in self.parse("оренда 9000, інтернет 300")] == ["Оренда", "Інтернет"]
        assert [x["type"] for x in self.parse("add rent 8000 and save 5000 for laptop in 3 months")] == [
            "add_obligation", "add_goal"]

    def test_a_thousands_separator_is_not_a_clause_boundary(self):
        a = self.parse("add rent 12 000 per month")
        assert len(a) == 1 and a[0]["amount"] == 12000.0

    def test_goal_deadline_in_days(self):
        a = self.parse("goal laptop 50000 in 90 days")
        assert a[0]["deadline"] == (self.TODAY + timedelta(days=90)).isoformat()

    def test_clauses_without_numbers_are_ignored_and_the_result_is_capped(self):
        assert self.parse("привіт; як справи, дякую") == []
        many = "; ".join(f"rent{i} {100 + i}" for i in range(9))
        assert len(self.parse(many)) == 5

    def test_questions_and_numberless_text_do_nothing(self):
        assert self.parse("Скільки я можу витрачати на день?") == []
        assert self.parse("Чи можу я купити телефон за 15000?") == []
        assert self.parse("привіт") == []


def test_chat_without_ai_key_uses_rule_parser(session):
    out = _service(session, FakeAI(available=False)).chat(1, "платіж інтернет 300")
    assert out["applied"][0]["type"] == "add_obligation"
    assert out["plan"]["obligations_total"] == 300.0


# ---------------------------------------------------------------- push alerts

from app.application.use_cases.plan.alerts import goal_alert, spending_alert  # noqa: E402


def _snap(spent, pool=10000.0):
    return {"spent_flexible": spent, "daily_pool": pool, "currency": "UAH", "days_left": 10}


class TestAlerts:
    def test_crossing_80_percent_warns_once(self):
        assert spending_alert(_snap(7000), _snap(8100)) is not None
        assert spending_alert(_snap(8100), _snap(8500)) is None          # already past: no repeat
        assert spending_alert(_snap(1000), _snap(2000)) is None

    def test_crossing_100_percent_is_the_limit_alert_even_if_80_skipped_too(self):
        title, _ = spending_alert(_snap(7000), _snap(10500))
        assert "вичерпано" in title

    def test_english_and_no_pool(self):
        title, _ = spending_alert(_snap(7000), _snap(8100), "en")
        assert "80%" in title
        assert spending_alert(_snap(0, 0), _snap(50, 0)) is None

    def test_goal_milestones(self):
        g = lambda p: {"progress": p, "name": "Trip", "saved_amount": p * 100, "target_amount": 100}  # noqa: E731
        assert "половина" in goal_alert(g(0.4), g(0.6), "UAH")[0]
        assert "досягнута" in goal_alert(g(0.9), g(1.0), "UAH")[0]
        assert goal_alert(g(0.6), g(0.7), "UAH") is None


class _Notifier:
    def __init__(self):
        self.sent = []

    def send_push_notification(self, user_id, title, body):
        self.sent.append((user_id, title, body))


def test_expense_that_crosses_80_percent_sends_one_push(session):
    notifier = _Notifier()
    svc = PlanService(SQLAlchemyPlanRepository(session), SQLAlchemyBudgetRepository(session),
                      SQLAlchemyTransactionRepository(session), FakeAI(), notifier, "en",
                      uow=SQLAlchemyUnitOfWork(session))
    today = date.today()
    first = _c(-20000, E, today, "CARD", "Big purchase")
    session.add(first)
    session.commit()
    svc.check_spending_alert(1, first)
    assert [n[1] for n in notifier.sent] == ["Large expense"]     # 67% of 30000: no budget alert yet
    notifier.sent.clear()
    second = _c(-5000, E, today, "CARD", "More")
    session.add(second)
    session.commit()
    svc.check_spending_alert(1, second)
    notifier.sent = [n for n in notifier.sent if n[1] != "Large expense"]
    assert len(notifier.sent) == 1 and "80%" in notifier.sent[0][1]
    third = _c(-100, E, today, "CARD", "Tiny")
    session.add(third)
    session.commit()
    svc.check_spending_alert(1, third)
    assert len(notifier.sent) == 1                                # no repeat


def test_income_never_triggers_spending_alert(session):
    notifier = _Notifier()
    svc = PlanService(SQLAlchemyPlanRepository(session), SQLAlchemyBudgetRepository(session),
                      SQLAlchemyTransactionRepository(session), FakeAI(), notifier,
                      uow=SQLAlchemyUnitOfWork(session))
    t = _c(5000, INC, date.today(), "CARD", "Salary")
    session.add(t)
    session.commit()
    svc.check_spending_alert(1, t)
    assert notifier.sent == []


def test_contributing_past_half_sends_goal_push(session):
    notifier = _Notifier()
    svc = PlanService(SQLAlchemyPlanRepository(session), SQLAlchemyBudgetRepository(session),
                      SQLAlchemyTransactionRepository(session), FakeAI(), notifier, "en",
                      uow=SQLAlchemyUnitOfWork(session))
    g = svc.add_goal(1, "Trip", 1000, None)
    svc.contribute(1, g.id, 400)
    assert notifier.sent == []
    svc.contribute(1, g.id, 200)
    assert len(notifier.sent) == 1 and "halfway" in notifier.sent[0][1]
    svc.contribute(1, g.id, 500)
    assert "reached" in notifier.sent[1][1]


def test_push_failure_never_breaks_the_action(session):
    class Boom:
        def send_push_notification(self, *a):
            raise RuntimeError("apns down")
    svc = PlanService(SQLAlchemyPlanRepository(session), SQLAlchemyBudgetRepository(session),
                      SQLAlchemyTransactionRepository(session), FakeAI(), Boom(),
                      uow=SQLAlchemyUnitOfWork(session))
    g = svc.add_goal(1, "Trip", 100, None)
    assert svc.contribute(1, g.id, 100).saved_amount == D("100.00")


def test_chat_can_change_monthly_income_without_ai(session):
    out = _service(session, FakeAI(available=False)).chat(1, "нет, мені нада змінить суму місячного бюджету з 10 000грн, на 17 000грн")
    assert out["applied"] == [{"type": "set_income", "amount": 17000.0}]
    assert out["plan"]["income"] == 17000.0
    assert "17" in out["reply"]


def test_purchase_verdict_is_ours_even_when_the_model_chats(session):
    out = _service(session, FakeAI(reply="Гарна ідея!")).chat(1, "Чи можу купити ноутбук за 500000 грн?", tone="BUDDY")
    assert out["reply"].startswith("Гарна ідея! ")
    assert "Ні" in out["reply"]


def test_accountant_gets_the_verdict_without_a_model_sentence(session):
    out = _service(session, FakeAI(reply="Гарна ідея!")).chat(1, "Чи можу купити ноутбук за 500000 грн?")
    assert out["reply"].startswith("Ні")


def test_accountant_chats_back_when_nothing_factual_was_asked(session):
    out = _service(session, FakeAI(reply="Усе гаразд.")).chat(1, "привіт")
    assert out["reply"].startswith("Усе гаразд. ")


class _SpyAI(FakeAI):
    def __init__(self):
        super().__init__(reply="ок")
        self.seen = []

    def narrate_plan(self, message, plan, applied, rejected):
        self.seen.append(plan.get("style_samples"))
        return self.reply


def test_buddy_tone_passes_the_users_recent_messages_as_style_samples(session):
    from app.application.services import plan_chat_service
    plan_chat_service._recent_messages.clear()   # module-level memory: other tests may have used this user
    ai = _SpyAI()
    svc = _service(session, ai)
    svc.chat(1, "ало шо там по бабкам", tone="BUDDY")
    svc.chat(1, "ну ти даєш 100", tone="BUDDY")
    assert ai.seen[0] == ["ало шо там по бабкам"]
    assert ai.seen[1] == ["ало шо там по бабкам", "ну ти даєш 100"]


def test_accountant_tone_never_records_the_users_messages(session):
    ai = _SpyAI()
    svc = _service(session, ai)
    svc.chat(1, "Скільки можна витрачати?", tone="ACCOUNTANT")
    assert ai.seen == [[]]


def test_chat_does_not_record_an_expense_when_the_user_only_asks(session):
    ai = FakeAI(actions=[{"type": "log_cash_expense", "description": "кросівки", "amount": 4000, "category": "WANTS"}],
                reply="Хмм")
    out = _service(session, ai).chat(1, "хочу кросівки за 4000 грн, шо скажеш")
    assert out["applied"] == []
    assert "Ні" in out["reply"] or "Можна" in out["reply"] or "Так" in out["reply"]   # answered as a purchase question


def test_rule_parser_understands_logged_cash_and_english_bills():
    from app.application.use_cases.plan.rule_parser import parse_message
    cash = parse_message("Записав готівкою 150 на каву", [])
    assert cash and cash[0]["type"] == "log_cash_expense" and cash[0]["amount"] == 150
    bill = parse_message("Add a bill internet 300", [])
    assert bill and bill[0]["type"] == "add_obligation" and bill[0]["name"] == "Internet"
