"""Plan chat, alerts and bank import edge cases."""
import asyncio
from datetime import date, timedelta
from decimal import Decimal

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlmodel import Session, select

from api_support import memory_engine, month_bounds, seed_budget, seed_user
from fakes import FakeAI
from plan_support import make_plan_stack
from test_money_and_budgets import _Notifier, bank_item, stored_transactions, tx_service, webhook
from app.application.dto.transaction_dto import CreateTransactionDTO, UpdateTransactionDTO
from app.application.services.plan_chat_service import PlanChatService
from app.application.use_cases.plan.action_guard import evidenced, has_evidence, target_mentioned
from app.application.use_cases.plan.amounts import amounts_in
from app.application.use_cases.plan.rule_parser import parse_message
from app.core.database import get_session
from app.domain.errors import DuplicateError
from app.infrastructure.persistence.plan_model import GoalModel
from app.main import app
from app.presentation.middleware.error_handler import register_exception_handlers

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


# Editing an expense does not repeat pushes

class TestEditingAnExpenseDoesNotRepeatPushes:
    """A description-only edit must not resend the pushes."""

    def _setup(self, db, amount=8500):
        seed_user(db)
        seed_budget(db, income="10000", needs="5000", wants="3000", savings="2000")
        notifier = _Notifier()
        service = tx_service(db, notifier)
        saved = service.create_transaction(1, CreateTransactionDTO(amount=amount, description="Laptop",
                                                                   category="WANTS"))
        return service, notifier, saved

    def test_a_new_description_sends_nothing(self, db):
        service, notifier, saved = self._setup(db)
        assert [title for title, _ in notifier.sent] == ["Large expense", "80% of your budget used"]
        first = len(notifier.sent)
        service.update_transaction(saved.id, 1, UpdateTransactionDTO(description="Laptop (work)"))
        assert notifier.sent[first:] == []

    def test_a_new_category_that_crosses_nothing_sends_nothing(self, db):
        service, notifier, saved = self._setup(db)
        first = len(notifier.sent)
        service.update_transaction(saved.id, 1, UpdateTransactionDTO(category="NEEDS"))
        assert notifier.sent[first:] == []

    def test_raising_the_amount_over_a_threshold_still_pushes(self, db):
        service, notifier, saved = self._setup(db, amount=500)
        assert notifier.sent == []
        service.update_transaction(saved.id, 1, UpdateTransactionDTO(amount=9000))
        titles = [title for title, _ in notifier.sent]
        assert "Large expense" in titles and "80% of your budget used" in titles

    def test_raising_an_already_large_amount_does_not_repeat_the_large_expense_push(self, db):
        service, notifier, saved = self._setup(db, amount=1500)
        assert [title for title, _ in notifier.sent] == ["Large expense"]
        service.update_transaction(saved.id, 1, UpdateTransactionDTO(amount=1600))
        assert [title for title, _ in notifier.sent] == ["Large expense"]


# Chat cash uses the budget currency

def test_cash_from_the_chat_is_recorded_in_the_budget_currency(db):
    seed_user(db)
    seed_budget(db, income="1000", currency="USD")
    stack = make_plan_stack(db, FakeAI(available=False))
    before = stack.get_plan(1)["spent_flexible"]
    out = stack.chat(1, "купив каву за 5 готівкою")
    assert out["applied"] and out["applied"][0]["type"] == "log_cash_expense"
    assert stored_transactions(db)[-1].currency == "USD"
    assert stack.get_plan(1)["spent_flexible"] > before


# Zero-amount webhook item

def test_a_webhook_with_amount_zero_is_ignored_with_200(db, auth):
    r = webhook(bank_item("zero", kopecks=0))
    assert r.status_code == 200 and r.json()["status"] == "ignored"
    assert stored_transactions(db) == []


def test_an_item_of_zero_in_a_statement_pull_does_not_stop_the_rest(db):
    seed_user(db)
    result = tx_service(db).import_bank_items(1, [bank_item("a", kopecks=-1000), bank_item("zero", kopecks=0),
                                                  bank_item("b", kopecks=-2000)])
    assert result == {"synced": 2, "skipped": 1}
    assert [t.mono_transaction_id for t in stored_transactions(db)] == ["a", "b"]


# No write without an active budget

def test_a_contribution_without_a_budget_is_404_and_saves_nothing(db):
    headers = seed_user(db)
    db.add(GoalModel(user_id=1, name="Відпустка", target_amount=D("10000"), saved_amount=D("0")))
    db.commit()
    goal = db.exec(select(GoalModel)).one()
    r = client.post(f"/api/v1/plan/goals/{goal.id}/contribute", headers=headers, json={"amount": 4000})
    assert r.status_code == 404
    db.expire_all()
    assert db.get(GoalModel, goal.id).saved_amount == D("0.00")


def test_a_goal_or_an_obligation_without_a_budget_is_404_and_saves_nothing(db):
    headers = seed_user(db)
    assert client.post("/api/v1/plan/goals", headers=headers,
                       json={"name": "Відпустка", "target_amount": 10000}).status_code == 404
    assert client.post("/api/v1/plan/obligations", headers=headers,
                       json={"name": "Оренда", "amount": 8000}).status_code == 404
    assert db.exec(select(GoalModel)).all() == []


def test_with_a_budget_the_contribution_is_saved_with_its_period(db):
    headers = seed_user(db)
    seed_budget(db)
    db.add(GoalModel(user_id=1, name="Відпустка", target_amount=D("10000"), saved_amount=D("0")))
    db.commit()
    goal = db.exec(select(GoalModel)).one()
    r = client.post(f"/api/v1/plan/goals/{goal.id}/contribute", headers=headers, json={"amount": 4000})
    assert r.status_code == 200
    db.expire_all()
    stored = db.get(GoalModel, goal.id)
    assert stored.contributed_this_period == D("4000.00") and stored.contribution_period_start == month_bounds()[0]


# Command verbs are not part of a name

@pytest.mark.parametrize("message, kind, name", [
    ("Встанови ціль машина 200000 за 24 місяці, мій дохід 40000", "add_goal", "Машина"),
    ("Постав ціль відпустка 30000, бюджет дозволяє", "add_goal", "Відпустка"),
    ("зроби нагадування: оренда 8000, бо бюджет малий", "add_obligation", "Оренда"),
    ("кредит 5000 1 числа", "add_obligation", "Кредит"),
])
def test_offline_names_without_command_verbs(message, kind, name):
    actions = parse_message(message, [], date(2026, 10, 21))
    assert actions[0]["type"] == kind and actions[0]["name"] == name


# The resolved item is checked, not the model's string

@pytest.fixture
def stack(db):
    seed_user(db)
    seed_budget(db)
    setup = make_plan_stack(db, FakeAI(actions=[
        {"type": "add_goal", "name": "Машина", "target_amount": 200000},
        {"type": "add_obligation", "name": "Netflix", "amount": 300},
    ], reply="ok"))
    setup.chat(1, "додай ціль машина 200000 і щомісячний платіж Netflix 300")
    assert [g.name for g in setup.list_goals(1)] == ["Машина"]
    return db


def _rogue(db, actions):
    return make_plan_stack(db, FakeAI(actions=actions, reply="ok"))


def test_a_glued_name_does_not_delete_an_unrelated_goal(stack):
    """Removing an obligation must not delete a similarly named goal."""
    rogue = _rogue(stack, [{"type": "remove_obligation", "name": "Netflix"},
                           {"type": "remove_goal", "name": "Netflix Машина"}])
    out = rogue.chat(1, "видали підписку Netflix")
    assert out["applied"] == [{"type": "remove_obligation", "name": "Netflix"}]
    assert [g.name for g in rogue.list_goals(1)] == ["Машина"]


def test_a_glued_name_does_not_fund_an_unrelated_goal(stack):
    rogue = _rogue(stack, [{"type": "contribute_goal", "name": "Відпустка Машина", "amount": 2000}])
    out = rogue.chat(1, "відклав 2000 на відпустку")
    assert out["applied"] == []
    assert rogue.list_goals(1)[0].saved_amount == D("0")


def test_the_model_naming_the_goal_exactly_is_not_enough_either(stack):
    """Even with the exact name from the model, the message must name the goal."""
    rogue = _rogue(stack, [{"type": "remove_goal", "name": "Машина"}])
    assert rogue.chat(1, "видали платіж за пральну машинку")["applied"] == []
    assert [g.name for g in rogue.list_goals(1)] == ["Машина"]


def test_the_stem_of_another_word_is_not_evidence():
    assert not has_evidence({"type": "remove_goal", "name": "Машина"}, "видали платіж за пральну машинку")


def test_the_user_asking_for_it_still_works(stack):
    rogue = _rogue(stack, [{"type": "contribute_goal", "name": "Машина", "amount": 2000}])
    out = rogue.chat(1, "відклав 2000 на машину")
    assert out["applied"] == [{"type": "contribute_goal", "name": "Машина", "amount": 2000.0}]
    rogue = _rogue(stack, [{"type": "remove_goal", "name": "машина"}])
    assert rogue.chat(1, "видали ціль машина")["applied"] == [{"type": "remove_goal", "name": "Машина"}]


def test_find_never_picks_an_item_whose_name_is_only_part_of_the_models():
    class Item:
        def __init__(self, name):
            self.name = name
    goals = [Item("Машина"), Item("Відпустка")]
    assert PlanChatService._find(goals, "Netflix Машина") is None
    assert PlanChatService._find(goals, "машина").name == "Машина"


@pytest.mark.parametrize("name, message, expected", [
    ("Машина", "видали ціль машину", True),
    ("Відпустка", "поклав 2000 на відпустці", True),         # к/ц alternation
    ("Машина", "видали підписку Netflix", False),
    ("Машина", "видали пральну машинку", False),              # another word with the same beginning
    ("Нова машина", "відклав на машину", False),              # every word of the target's name is needed
    ("Підписка Netflix", "видали Netflix", True),             # generic words are not needed
    ("Netflix", "видали нетфлікс", True),                     # Cyrillic brand name
    ("Spotify", "видали нетфлікс", False),
])
def test_target_mentioned(name, message, expected):
    assert target_mentioned(name, message) is expected


# Transliterated brands

@pytest.mark.parametrize("action, message", [
    ({"type": "add_obligation", "name": "Netflix", "amount": 300}, "додай підписку нетфлікс 300"),
    ({"type": "add_obligation", "name": "Spotify", "amount": 99.99}, "підписка 99.99 на спотіфай"),
])
def test_a_brand_written_in_cyrillic_backs_its_latin_name(action, message):
    assert has_evidence(action, message)


# Amounts bound to their items

def test_amounts_swapped_between_two_items_are_dropped():
    message = "додай ціль машина 200000 і щомісячний платіж Netflix 300"
    swapped = [{"type": "add_goal", "name": "Машина", "target_amount": 300},
               {"type": "add_obligation", "name": "Netflix", "amount": 200000}]
    assert evidenced(swapped, message) == []
    right = [{"type": "add_goal", "name": "Машина", "target_amount": 200000},
             {"type": "add_obligation", "name": "Netflix", "amount": 300}]
    assert evidenced(right, message) == right


@pytest.mark.parametrize("message", [
    "відклав 2000 на відпустку і 3000 на машину",
    "2000 відклав на відпустку, 3000 на машину",
])
def test_both_word_orders_keep_their_amounts(message):
    right = [{"type": "contribute_goal", "name": "Відпустка", "amount": 2000},
             {"type": "contribute_goal", "name": "Машина", "amount": 3000}]
    assert evidenced(right, message) == right
    swapped = [{"type": "contribute_goal", "name": "Відпустка", "amount": 3000},
               {"type": "contribute_goal", "name": "Машина", "amount": 2000}]
    assert evidenced(swapped, message) == []


def test_three_obligations_in_one_list():
    actions = [{"type": "add_obligation", "name": "Оренда", "amount": 8000},
               {"type": "add_obligation", "name": "Інтернет", "amount": 300},
               {"type": "add_obligation", "name": "Комуналка", "amount": 2500}]
    assert evidenced(actions, "щомісячні платежі: оренда 8000, інтернет 300, комуналка 2 500 грн") == actions


def test_only_the_first_number_after_income_counts():
    message = "зміни дохід на 35000, а не 3500000"
    assert not has_evidence({"type": "set_income", "amount": 3500000}, message)
    assert has_evidence({"type": "set_income", "amount": 35000}, message)
    assert has_evidence({"type": "set_income", "amount": 17000}, "змінити бюджет з 10 000 на 17 000")


# Amount parsing boundaries

@pytest.mark.parametrize("message, amounts", [
    ("відклав 500 2 рази", [500, 2]),          # digit groups join only in threes
    ("оренда 8000 2 рази", [8000, 2]),
    ("10 000 і 2", [10000, 2]),
])
def test_n20_neighbouring_numbers_stay_apart(message, amounts):
    assert amounts_in(message) == [D(a) for a in amounts]


def _budget(auth, start: date, end: date):
    return client.post("/api/v1/budgets/", headers=auth, json={
        "monthly_income": 30000, "period_start_date": str(start), "period_end_date": str(end)})


def test_n28_budgets_sharing_one_day_overlap(db, auth):
    start, end = month_bounds()
    assert _budget(auth, start, end).status_code == 201
    assert _budget(auth, end, end + timedelta(days=20)).status_code == 409
    assert _budget(auth, end + timedelta(days=1), end + timedelta(days=21)).status_code == 201


def test_n29_a_budget_may_last_31_days_but_not_32(db, auth):
    start = date(2027, 1, 1)
    assert _budget(auth, start, start + timedelta(days=31)).status_code == 422     # 32 days
    assert _budget(auth, start, start + timedelta(days=30)).status_code == 201     # 31 days


def test_n27_the_global_duplicate_handler_answers_409_with_a_fixed_text():
    probe = FastAPI()
    register_exception_handlers(probe)

    @probe.get("/boom")
    def boom():
        raise DuplicateError('duplicate key value violates unique constraint "ix_secret" DETAIL: (email)=(a@b.c)')

    r = TestClient(probe).get("/boom")
    assert r.status_code == 409
    assert r.json() == {"detail": "This conflicts with data that is already stored"}


# Settings are saved off the event loop

def test_saving_the_settings_runs_in_the_thread_pool(db, monkeypatch):
    from app.infrastructure.repositories.sqlalchemy_user_repo import SQLAlchemyUserRepository
    headers = seed_user(db)
    original = SQLAlchemyUserRepository.update
    on_loop: list[bool] = []

    def update(self, user):
        try:
            asyncio.get_running_loop()
            on_loop.append(True)
        except RuntimeError:
            on_loop.append(False)
        return original(self, user)

    monkeypatch.setattr(SQLAlchemyUserRepository, "update", update)
    r = client.put("/api/v1/users/me/settings", headers=headers, json={"advisor_tone": "BUDDY"})
    assert r.status_code == 200 and r.json()["advisor_tone"] == "BUDDY"
    assert on_loop == [False]
