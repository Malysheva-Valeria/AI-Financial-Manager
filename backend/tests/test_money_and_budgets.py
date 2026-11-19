"""Money, bank import and budget edge cases."""
from datetime import date, datetime, timedelta, timezone
from decimal import Decimal
from unittest.mock import AsyncMock, MagicMock

import pytest
from fastapi.testclient import TestClient
from sqlmodel import Session, select

from api_support import memory_engine, month_bounds, security, seed_budget, seed_user
from fakes import FakeAI
from plan_support import make_plan_stack
from app.application.dto.transaction_dto import CreateTransactionDTO
from app.application.services.plan_service import PlanService
from app.application.services.transaction_service import TransactionService
from app.application.use_cases.plan.build_plan import build_plan
from app.application.use_cases.plan.replies import purchase_amount
from app.application.use_cases.plan.rule_parser import parse_message
from app.application.use_cases.user.update_tracking_mode import _pick_main_account
from app.core.database import get_session
from app.domain.entities import Goal
from app.domain.errors import ConflictError
from app.infrastructure.persistence.budget_model import BudgetModel
from app.infrastructure.persistence.plan_model import GoalModel
from app.infrastructure.persistence.transaction_model import TransactionModel
from app.infrastructure.persistence.unit_of_work import SQLAlchemyUnitOfWork
from app.infrastructure.repositories.sqlalchemy_budget_repo import SQLAlchemyBudgetRepository
from app.infrastructure.repositories.sqlalchemy_plan_repo import SQLAlchemyPlanRepository
from app.infrastructure.repositories.sqlalchemy_transaction_repo import SQLAlchemyTransactionRepository
from app.main import app
from app.shared.helpers import today as local_today

D = Decimal
client = TestClient(app)


@pytest.fixture
def db():
    engine = memory_engine()
    with Session(engine) as session:
        app.dependency_overrides[get_session] = lambda: session
        yield session
    app.dependency_overrides = {}
    engine.dispose()


@pytest.fixture
def auth(db):
    return seed_user(db, tracking_mode="AUTO_MONO", mono_account_id="acc-main", webhook_hash="h" * 32)


def tx_service(session, notifier=None) -> TransactionService:
    plans = PlanService(SQLAlchemyPlanRepository(session), SQLAlchemyBudgetRepository(session),
                        SQLAlchemyTransactionRepository(session), FakeAI(), notifier, "en",
                        uow=SQLAlchemyUnitOfWork(session))
    budget_service = MagicMock()
    budget_service.get_current_budget = lambda user_id: SQLAlchemyBudgetRepository(session).get_current(user_id)
    return TransactionService(SQLAlchemyTransactionRepository(session), FakeAI(), budget_service, MagicMock(),
                              spending_alert=plans.check_spending_alert, uow=SQLAlchemyUnitOfWork(session))


def bank_item(mono_id, kopecks=-9500, mcc=5411, when=None, **extra):
    when = when or datetime.now(timezone.utc)
    return {"id": mono_id, "amount": kopecks, "mcc": mcc, "description": "Shop", "time": int(when.timestamp()),
            "currencyCode": 980, **extra}


def webhook(item, account="acc-main"):
    return client.post(f"/api/v1/webhooks/monobank/{'h' * 32}",
                       json={"type": "StatementItem", "data": {"account": account, "statementItem": item}})


def stored_transactions(db):
    db.expire_all()
    return db.exec(select(TransactionModel).order_by(TransactionModel.id)).all()


class _Notifier:
    def __init__(self):
        self.sent = []

    def send_push_notification(self, user_id, title, body):
        self.sent.append((title, body))


# Goal contributions

class TestContributionDoesNotRaiseTheDailyAllowance:
    def test_contributing_to_a_goal_keeps_the_pool(self, db):
        """Money set aside stays out of the spendable pool."""
        seed_user(db)
        seed_budget(db, income="30000")
        stack = make_plan_stack(db, FakeAI())
        goal = stack.add_goal(1, "Car", 10000, local_today() + timedelta(days=25))
        before = stack.get_plan(1)
        stack.contribute(1, goal.id, 10000)
        after = stack.get_plan(1)
        assert after["remaining_pool"] == before["remaining_pool"]
        assert after["daily_allowance"] <= before["daily_allowance"]
        assert after["goals"][0]["saved_amount"] == 10000.0

    def test_a_contribution_beyond_the_planned_share_also_leaves_the_pool(self):
        goal = {"id": 1, "name": "Trip", "target": D("100000"), "saved": D("15000"), "deadline": None,
                "contributed": D("15000")}
        plan = build_plan(income=D("30000"), currency="UAH", obligations=[], goals=[goal], flexible_spent=D("0"),
                          today=date(2026, 9, 10), period_start=date(2026, 9, 1), period_end=date(2026, 9, 30))
        assert plan["daily_pool"] == 15000.0   # planned 6000, but 15000 was set aside

    def test_a_contribution_of_last_month_does_not_count_this_month(self):
        goal = Goal(user_id=1, name="Trip", target_amount=D("1000"))
        goal.contribute(D("300"), period_start=date(2026, 9, 1))
        goal.contribute(D("200"), period_start=date(2026, 10, 1))
        assert goal.contributed_in(date(2026, 10, 1)) == D("200")
        assert goal.contributed_in(date(2026, 9, 1)) == D("0")
        assert goal.saved_amount == D("500")


# Deleted rows and conflicts

class TestDeletedBankTransaction:
    def test_webhook_after_the_user_deleted_the_row_is_200_and_not_reimported(self, db, auth):
        assert webhook(bank_item("m-1")).json()["status"] == "created"
        tx_id = stored_transactions(db)[0].id
        assert client.delete(f"/api/v1/transactions/{tx_id}", headers=auth).status_code == 204
        again = webhook(bank_item("m-1"))
        assert again.status_code == 200 and again.json()["status"] == "duplicate"
        assert len(stored_transactions(db)) == 1   # still the one deleted row

    def test_sync_after_a_deletion_imports_the_new_items(self, db):
        seed_user(db)
        service = tx_service(db)
        service.import_bank_item(1, bank_item("a"))
        service.delete_transaction(stored_transactions(db)[0].id, 1)
        assert service.import_bank_items(1, [bank_item("a"), bank_item("b"), bank_item("c")]) == \
            {"synced": 2, "skipped": 1}
        assert sorted(t.mono_transaction_id for t in stored_transactions(db)) == ["a", "b", "c"]


class TestIdempotencyKey:
    """Idempotency branch of the service."""

    def body(self, amount=10, description="Coffee"):
        return {"type": "EXPENSE", "amount": amount, "description": description, "category": "WANTS"}

    def test_same_key_twice_gives_the_same_transaction_and_one_row(self, db, auth):
        h = {**auth, "Idempotency-Key": "key-aaaaaaaa1"}
        first = client.post("/api/v1/transactions/", json=self.body(), headers=h)
        second = client.post("/api/v1/transactions/", json=self.body(), headers=h)
        assert first.status_code == second.status_code == 201
        assert first.json()["id"] == second.json()["id"]
        assert len(stored_transactions(db)) == 1

    def test_different_keys_make_different_rows(self, db, auth):
        a = client.post("/api/v1/transactions/", json=self.body(), headers={**auth, "Idempotency-Key": "key-aaaaaaaa1"})
        b = client.post("/api/v1/transactions/", json=self.body(20, "Tea"),
                        headers={**auth, "Idempotency-Key": "key-bbbbbbbb2"})
        assert a.json()["id"] != b.json()["id"] and b.json()["amount"] == 20.0
        assert len(stored_transactions(db)) == 2

    def test_another_users_key_never_returns_their_transaction(self, db, auth):
        other = seed_user(db, user_id=2)
        mine = client.post("/api/v1/transactions/", json=self.body(), headers={**auth, "Idempotency-Key": "key-shared01"})
        theirs = client.post("/api/v1/transactions/", json=self.body(99, "Theirs"),
                             headers={**other, "Idempotency-Key": "key-shared01"})
        assert theirs.json()["id"] != mine.json()["id"] and theirs.json()["user_id"] == "2"

    def test_same_key_after_the_transaction_was_deleted_is_409_not_500(self, db, auth):
        h = {**auth, "Idempotency-Key": "key-aaaaaaaa1"}
        created = client.post("/api/v1/transactions/", json=self.body(), headers=h).json()
        assert client.delete(f"/api/v1/transactions/{created['id']}", headers=auth).status_code == 204
        again = client.post("/api/v1/transactions/", json=self.body(), headers=h)
        assert again.status_code == 409
        assert "deleted" in again.json()["detail"]

    def test_the_service_raises_a_conflict_for_a_deleted_original(self, db):
        seed_user(db)
        service = tx_service(db)
        dto = CreateTransactionDTO(amount=10, description="x", category="WANTS", idempotency_key="key-zzzzzzzz")
        t = service.create_transaction(1, dto)
        service.delete_transaction(t.id, 1)
        with pytest.raises(ConflictError):
            service.create_transaction(1, dto)


@pytest.mark.parametrize("amount", [0.001, 0.004])
def test_an_amount_below_a_cent_is_422_not_500(db, auth, amount):
    r = client.post("/api/v1/transactions/", json={"type": "EXPENSE", "amount": amount, "category": "NEEDS"},
                    headers=auth)
    assert r.status_code == 422


@pytest.mark.parametrize("path, body", [
    ("/api/v1/transactions/", '{"type": "EXPENSE", "amount": NaN, "category": "NEEDS"}'),
    ("/api/v1/transactions/", '{"type": "EXPENSE", "amount": -Infinity, "category": "NEEDS"}'),
    ("/api/v1/plan/obligations", '{"name": "Rent", "amount": NaN}'),
])
def test_nan_and_infinity_are_422_not_500(db, auth, path, body):
    seed_budget(db)
    r = client.post(path, content=body, headers={**auth, "Content-Type": "application/json"})
    assert r.status_code == 422
    assert isinstance(r.json()["detail"], list)


# Currency, cash and bank import

def test_a_transaction_in_another_currency_is_not_counted_as_hryvnias(db, auth):
    seed_budget(db)
    before = client.get("/api/v1/plan/", headers=auth).json()
    r = client.post("/api/v1/transactions/", headers=auth,
                    json={"type": "EXPENSE", "amount": 100, "currency": "USD", "category": "WANTS"})
    assert r.status_code == 201
    after = client.get("/api/v1/plan/", headers=auth).json()
    assert after["spent_flexible"] == before["spent_flexible"]
    start, end = month_bounds()
    summary = client.get(f"/api/v1/transactions/summary?start={start}&end={end}", headers=auth).json()
    assert summary["total_expense"] == 0.0 and summary["currency"] == "UAH"


def test_a_foreign_purchase_on_the_hryvnia_card_is_stored_in_hryvnias(db, auth):
    r = webhook(bank_item("m-3", kopecks=-450000, operationAmount=-10000, currencyCode=978))
    assert r.json()["status"] == "created"
    row = stored_transactions(db)[0]
    assert (row.amount, row.currency) == (D("4500.00"), "UAH")


def test_the_hryvnia_card_is_picked_as_the_tracked_account():
    accounts = [{"id": "usd-black", "type": "black", "currencyCode": 840},
                {"id": "uah-white", "type": "white", "currencyCode": 980}]
    assert _pick_main_account(accounts) == "uah-white"
    assert _pick_main_account([{"id": "only-usd", "type": "black", "currencyCode": 840}]) == "only-usd"


def test_a_webhook_for_another_account_of_the_client_is_ignored(db, auth):
    r = webhook(bank_item("m-2", kopecks=200000, mcc=4829), account="acc-jar-OTHER")
    assert r.status_code == 200 and r.json()["status"] == "ignored"
    assert stored_transactions(db) == []


def test_the_bank_date_is_the_kyiv_calendar_day(db, auth):
    half_past_midnight_in_kyiv = datetime(2026, 10, 31, 22, 30, tzinfo=timezone.utc)
    webhook(bank_item("m-4", when=half_past_midnight_in_kyiv))
    assert stored_transactions(db)[0].transaction_date == date(2026, 11, 1)


def test_ios_fs4_a_cash_withdrawal_is_not_an_expense_in_the_summary(db, auth):
    webhook(bank_item("atm-s", kopecks=-200000, mcc=6011))
    webhook(bank_item("shop-s", kopecks=-47050, mcc=5411))
    start, end = month_bounds()
    summary = client.get(f"/api/v1/transactions/summary?start={start}&end={end}", headers=auth).json()
    assert summary["total_expense"] == 470.5
    assert summary["expense_by_category"]["NEEDS"] == 470.5 and summary["expense_by_category"]["WANTS"] == 0.0


# Editing bank transactions

def test_editing_a_bank_cash_withdrawal_keeps_its_payment_method(db, auth):
    seed_budget(db)
    webhook(bank_item("atm-1", kopecks=-300000, mcc=6011))
    tx = stored_transactions(db)[0]
    plan_before = client.get("/api/v1/plan/", headers=auth).json()
    # exactly what the iOS app sends when only the description is changed
    r = client.put(f"/api/v1/transactions/{tx.id}", headers=auth, json={
        "type": "EXPENSE", "amount": 3000, "source": "MONOBANK", "category": "WANTS", "description": "ATM",
        "transaction_date": tx.transaction_date.isoformat(), "payment_method": "CARD"})
    assert r.status_code == 200 and r.json()["payment_method"] == "CASH_WITHDRAWAL"
    plan_after = client.get("/api/v1/plan/", headers=auth).json()
    assert plan_after["cash"]["withdrawn_this_period"] == plan_before["cash"]["withdrawn_this_period"] == 3000.0
    # without payment_method, as iOS sends it
    r = client.put(f"/api/v1/transactions/{tx.id}", headers=auth, json={
        "type": "EXPENSE", "amount": 3000, "category": "WANTS", "description": "ATM 2"})
    assert r.json()["payment_method"] == "CASH_WITHDRAWAL"


def test_a_manual_transaction_can_still_switch_between_card_and_cash(db, auth):
    created = client.post("/api/v1/transactions/", headers=auth,
                          json={"type": "EXPENSE", "amount": 50, "category": "WANTS", "payment_method": "CARD"}).json()
    r = client.put(f"/api/v1/transactions/{created['id']}", headers=auth,
                   json={"type": "EXPENSE", "amount": 50, "category": "WANTS", "payment_method": "CASH"})
    assert r.json()["payment_method"] == "CASH"


# Push alerts

def test_incoming_money_never_triggers_the_large_expense_push(db):
    seed_user(db)
    seed_budget(db)
    notifier = _Notifier()
    tx_service(db, notifier).import_bank_item(1, bank_item("salary", kopecks=3_000_000, mcc=0))
    assert notifier.sent == []


def test_a_large_expense_push_is_localised_and_names_the_expense(db):
    seed_user(db)
    seed_budget(db, income="100000")
    notifier = _Notifier()
    tx_service(db, notifier).create_transaction(1, CreateTransactionDTO(amount=1500, description="Laptop bag",
                                                                         category="WANTS"))
    assert notifier.sent == [("Large expense", 'You spent 1500 UAH: "Laptop bag".')]


def test_a_statement_pull_sends_no_push_per_item(db):
    seed_user(db)
    seed_budget(db)
    notifier = _Notifier()
    tx_service(db, notifier).import_bank_items(1, [bank_item(f"x{i}", kopecks=-500000) for i in range(3)])
    assert notifier.sent == []


def test_a_cash_expense_from_the_chat_checks_the_spending_alert(db):
    seed_user(db)
    seed_budget(db, income="1000")
    notifier = _Notifier()
    plans = PlanService(SQLAlchemyPlanRepository(db), SQLAlchemyBudgetRepository(db),
                        SQLAlchemyTransactionRepository(db), FakeAI(), notifier, "en", uow=SQLAlchemyUnitOfWork(db))
    plans.log_cash_expense(1, "Groceries", 900, "NEEDS")
    assert any("80%" in title or "used up" in title for title, _ in notifier.sent)


# Budgets

def test_an_overlapping_budget_is_a_conflict(db, auth):
    start, end = month_bounds()
    first = client.post("/api/v1/budgets/", headers=auth, json={
        "monthly_income": 30000, "period_start_date": str(start), "period_end_date": str(end)})
    assert first.status_code == 201
    overlap = client.post("/api/v1/budgets/", headers=auth, json={
        "monthly_income": 30000, "period_start_date": str(start + timedelta(days=9)),
        "period_end_date": str(start + timedelta(days=38))})
    assert overlap.status_code == 409


def test_a_budget_longer_than_a_month_is_rejected(db, auth):
    r = client.post("/api/v1/budgets/", headers=auth, json={
        "monthly_income": 30000, "period_start_date": "2026-01-01", "period_end_date": "2027-12-31"})
    assert r.status_code == 422


def test_a_duplicate_budget_answers_with_a_human_text_not_the_database_error(db, auth):
    start, end = month_bounds()
    body = {"monthly_income": 30000, "period_start_date": str(start), "period_end_date": str(end)}
    client.post("/api/v1/budgets/", headers=auth, json=body)
    r = client.post("/api/v1/budgets/", headers=auth, json=body)
    assert r.status_code == 409
    detail = r.json()["detail"]
    assert "constraint" not in detail.lower() and "UNIQUE" not in detail and "budgets." not in detail


# PATCH /budgets/{id}

class TestPatchBudget:
    def patch(self, auth, budget_id, body):
        return client.patch(f"/api/v1/budgets/{budget_id}", headers=auth, json=body)

    def test_income_only_with_the_standard_split(self, db, auth):
        b = seed_budget(db, income="10000")
        r = self.patch(auth, b.id, {"monthly_income": 20000}).json()
        assert (r["monthly_income"], r["allocated_needs"], r["allocated_wants"], r["allocated_savings"]) == \
            (20000.0, 10000.0, 6000.0, 4000.0)

    def test_income_only_keeps_a_custom_split(self, db, auth):
        b = seed_budget(db, income="10000", needs="6000", wants="1000", savings="3000")
        r = self.patch(auth, b.id, {"monthly_income": 20000}).json()
        assert (r["allocated_needs"], r["allocated_wants"], r["allocated_savings"]) == (12000.0, 2000.0, 6000.0)

    def test_limits_only(self, db, auth):
        b = seed_budget(db, income="10000")
        r = self.patch(auth, b.id, {"allocated_needs": 7000, "allocated_wants": 2000, "allocated_savings": 1000})
        assert r.status_code == 200 and r.json()["allocated_needs"] == 7000.0 and r.json()["monthly_income"] == 10000.0

    def test_income_and_limits_together(self, db, auth):
        b = seed_budget(db, income="10000")
        r = self.patch(auth, b.id, {"monthly_income": 12000, "allocated_needs": 6000, "allocated_wants": 4000,
                                    "allocated_savings": 2000})
        assert r.status_code == 200 and r.json()["monthly_income"] == 12000.0

    @pytest.mark.parametrize("body", [
        {"allocated_needs": 1, "allocated_wants": 1, "allocated_savings": 1},   # does not add up to the income
        {"monthly_income": 12000, "allocated_needs": 6000},                     # M14: a partial set of limits
        {},
    ])
    def test_invalid_bodies_are_422(self, db, auth, body):
        b = seed_budget(db, income="10000")
        assert self.patch(auth, b.id, body).status_code == 422
        db.expire_all()
        assert db.get(BudgetModel, b.id).monthly_income == D("10000.00")

    def test_someone_elses_budget_is_404(self, db, auth):
        seed_user(db, user_id=2)
        theirs = seed_budget(db, user_id=2, income="10000")
        assert self.patch(auth, theirs.id, {"monthly_income": 1}).status_code == 404


def test_the_chat_keeps_a_custom_split_like_patch_does(db):
    """Custom limits keep their ratios when the income changes."""
    seed_user(db)
    b = seed_budget(db, income="10000", needs="6000", wants="1000", savings="3000")
    out = make_plan_stack(db, FakeAI(available=False)).chat(1, "змінити бюджет на 20000")
    assert out["applied"] == [{"type": "set_income", "amount": 20000.0}]
    db.expire_all()
    stored = db.get(BudgetModel, b.id)
    assert (stored.needs_allocated, stored.wants_allocated, stored.savings_allocated) == (
        D("12000.00"), D("2000.00"), D("6000.00"))


# Chat parsing

@pytest.mark.parametrize("message", [
    "Встанови ціль машина 200000 за 24 місяці, мій дохід 40000",
    "Постав ціль відпустка 30000, бюджет дозволяє",
    "зроби нагадування: оренда 8000, бо бюджет малий",
])
def test_phrases_do_not_change_the_income_offline(db, message):
    seed_user(db)
    seed_budget(db, income="30000")
    out = make_plan_stack(db, FakeAI(available=False)).chat(1, message)
    assert all(a["type"] != "set_income" for a in out["applied"])
    db.expire_all()
    assert db.exec(select(BudgetModel)).one().monthly_income == D("30000.00")


@pytest.mark.parametrize("message, amount", [
    ("змінити суму місячного бюджету з 10 000грн, на 17 000грн", 17000.0),
    ("постав дохід 25000", 25000.0),
    ("мій дохід тепер 40 000", 40000.0),
    ("set my monthly income to 1,200", 1200.0),
])
def test_an_explicit_income_change_still_works_offline(message, amount):
    assert parse_message(message, [], date(2026, 10, 21)) == [{"type": "set_income", "amount": amount}]


@pytest.mark.parametrize("message, amount", [
    ("оренда 8000 2 рази на місяць", 8000.0),
    ("кредит 5000 1 числа", 5000.0),
    ("оренда 10 000", 10000.0),
])
def test_neighbouring_numbers_are_not_glued_together(message, amount):
    actions = parse_message(message, [], date(2026, 10, 21))
    assert actions[0]["type"] == "add_obligation" and actions[0]["amount"] == amount


@pytest.mark.parametrize("message, amount", [
    ("can I buy a phone for 1,200?", 1200.0),
    ("чи можу купити телефон за 1.500?", 1500.0),
    ("можна каву за 12,50 грн?", 12.5),
    ("чи можу купити ноутбук за 35к?", 35000.0),
])
def test_thousands_separators_in_a_purchase_question(message, amount):
    assert purchase_amount(message) == amount


# Rounding and cash numbers

def test_cash_numbers_are_rounded_to_kopecks(db, auth):
    seed_budget(db)
    webhook(bank_item("atm", kopecks=-300000, mcc=6011, when=datetime.now(timezone.utc) - timedelta(days=3)))
    cash = client.get("/api/v1/plan/", headers=auth).json()["cash"]
    for value in cash.values():
        assert round(value, 2) == value


def test_m17_another_users_goal_cannot_be_funded_or_deleted(db):
    seed_user(db)
    seed_user(db, user_id=2)
    stack = make_plan_stack(db, FakeAI())
    goal = stack.add_goal(1, "Trip", 1000, None)
    assert stack.contribute(2, goal.id, 500) is None
    assert stack.remove_goal(2, goal.id) is False
    db.expire_all()
    assert db.get(GoalModel, goal.id).saved_amount == D("0.00")


def test_m05_savings_spending_is_not_everyday_spending(db, auth):
    seed_budget(db)
    client.post("/api/v1/transactions/", headers=auth,
                json={"type": "EXPENSE", "amount": 5000, "category": "SAVINGS", "description": "To deposit"})
    assert client.get("/api/v1/plan/", headers=auth).json()["spent_flexible"] == 0.0


def test_m07_a_goal_due_in_ten_days_asks_for_its_remainder_not_three_times_it():
    plan = build_plan(income=D("30000"), currency="UAH", obligations=[],
                      goals=[{"id": 1, "name": "Gift", "target": D("3000"), "saved": D("0"),
                              "deadline": date(2026, 9, 20)}],
                      flexible_spent=D("0"), today=date(2026, 9, 10), period_start=date(2026, 9, 1),
                      period_end=date(2026, 9, 30))
    assert plan["goals"][0]["monthly_contribution"] == 3000.0


# Bank webhook

def test_deleting_the_account_asks_the_bank_to_stop_the_webhook(db, monkeypatch):
    from app.core.config import settings
    from app.infrastructure.external.monobank_gateway import MonobankGateway
    from app.infrastructure.security.encryption_handler import EncryptionHandler
    monkeypatch.setattr(settings, "public_base_url", "https://api.example.com")
    token = EncryptionHandler().encrypt("mono-token")
    headers = seed_user(db, tracking_mode="AUTO_MONO", mono_token=token, mono_account_id="acc", webhook_hash="h" * 32)
    register = AsyncMock(return_value=True)
    monkeypatch.setattr(MonobankGateway, "register_webhook", register)
    assert client.delete("/api/v1/users/me", headers=headers).status_code == 204
    register.assert_awaited_once_with("mono-token", "")


def test_a_bank_failure_does_not_block_the_deletion(db, monkeypatch):
    from app.core.config import settings
    from app.infrastructure.external.monobank_gateway import MonobankGateway
    monkeypatch.setattr(settings, "public_base_url", "https://api.example.com")
    headers = seed_user(db, tracking_mode="AUTO_MONO", mono_token="not-decryptable", webhook_hash="h" * 32)
    monkeypatch.setattr(MonobankGateway, "register_webhook", AsyncMock(side_effect=RuntimeError("down")))
    assert client.delete("/api/v1/users/me", headers=headers).status_code == 204


def test_switching_to_manual_removes_the_webhook(db, monkeypatch):
    from app.core.config import settings
    from app.infrastructure.external.monobank_gateway import MonobankGateway
    from app.infrastructure.security.encryption_handler import EncryptionHandler
    monkeypatch.setattr(settings, "public_base_url", "https://api.example.com")
    headers = seed_user(db, tracking_mode="AUTO_MONO", mono_token=EncryptionHandler().encrypt("tok"),
                        webhook_hash="h" * 32)
    register = AsyncMock(return_value=True)
    monkeypatch.setattr(MonobankGateway, "register_webhook", register)
    r = client.put("/api/v1/users/me/settings", headers=headers, json={"tracking_mode": "MANUAL"})
    assert r.status_code == 200
    register.assert_awaited_once_with("tok", "")


def test_security_helper_tokens_are_for_seeded_users():
    assert security.decode_access_token(security.create_access_token(1)).user_id == 1
