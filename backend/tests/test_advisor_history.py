"""Advisor conversation: saved history, paging, clearing, and follow-up purchase questions."""
import pytest
from fastapi.testclient import TestClient
from sqlmodel import Session, select

from api_support import memory_engine, seed_budget, seed_user
from app.core.database import get_session
from app.infrastructure.persistence.chat_message_model import ChatMessageModel
from app.main import app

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
    headers = seed_user(db)
    seed_budget(db, income="30000")
    return headers


def say(auth, text):
    r = client.post("/api/v1/plan/chat", json={"message": text}, headers=auth)
    assert r.status_code == 200, r.text
    return r.json()["reply"]


def history(auth, **params):
    r = client.get("/api/v1/plan/chat/history", params=params, headers=auth)
    assert r.status_code == 200, r.text
    return r.json()


def test_the_conversation_is_saved_in_order(auth):
    reply = say(auth, "Чи можу купити піцу за 340?")
    data = history(auth)
    assert [(m["role"], m["text"]) for m in data["messages"]] == [
        ("user", "Чи можу купити піцу за 340?"), ("assistant", reply)]
    assert data["has_more"] is False


def test_older_messages_come_page_by_page(auth):
    for i in range(3):
        say(auth, f"Чи можу купити каву за {50 + i}?")
    newest = history(auth, limit=4)
    assert len(newest["messages"]) == 4 and newest["has_more"] is True
    older = history(auth, limit=4, before_id=newest["messages"][0]["id"])
    assert len(older["messages"]) == 2 and older["has_more"] is False
    assert older["messages"][-1]["id"] < newest["messages"][0]["id"]


def test_clearing_deletes_only_my_history(db, auth):
    other = seed_user(db, user_id=2)
    seed_budget(db, user_id=2)
    say(auth, "Чи можу купити піцу за 340?")
    say(other, "Чи можу купити піцу за 200?")
    assert client.delete("/api/v1/plan/chat/history", headers=auth).status_code == 204
    assert history(auth)["messages"] == []
    assert len(history(other)["messages"]) == 2


def test_history_needs_a_signed_in_user():
    assert client.get("/api/v1/plan/chat/history").status_code == 401


def test_and_also_adds_to_the_previous_purchase(auth):
    say(auth, "Чи можу купити піцу за 340")
    reply = say(auth, "і ще кокаколу за 100")
    assert "440" in reply and "Не зрозуміла" not in reply


def test_and_also_without_a_previous_question_is_not_a_follow_up(auth):
    reply = say(auth, "і ще 100")
    assert "Разом з попереднім" not in reply


def test_price_after_za_is_a_purchase_question(auth):
    reply = say(auth, "піца за 340")
    assert "340" in reply and "Не зрозуміла" not in reply


def test_history_is_capped(db, auth, monkeypatch):
    import app.application.services.plan_chat_service as chat
    monkeypatch.setattr(chat, "HISTORY_LIMIT", 4)
    for i in range(3):
        say(auth, f"Чи можу купити каву за {50 + i}?")
    assert len(db.exec(select(ChatMessageModel)).all()) == 4


def test_deleting_the_account_deletes_the_history(db, auth):
    say(auth, "Чи можу купити піцу за 340?")
    assert client.delete("/api/v1/users/me", headers=auth).status_code == 204
    assert db.exec(select(ChatMessageModel)).all() == []
