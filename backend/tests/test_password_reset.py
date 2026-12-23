"""Forgotten password: emailed code, attempts, expiry, and the effect on old sessions."""
from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine, select

from app.application.use_cases.auth.password_reset import MAX_ATTEMPTS
from app.core.database import get_session
from app.domain.interfaces.email_sender import IEmailSender
from app.infrastructure.persistence.password_reset_model import PasswordResetCodeModel
from app.infrastructure.rate_limit.memory_limiter import SlidingWindowLimiter
from app.main import app
from app.presentation.api.dependencies import get_email_sender, get_login_limiter

client = TestClient(app)
PASSWORD = "Str0ng-Password1"
NEW_PASSWORD = "N3w-Password!"
EMAIL = "owner@example.com"


class Outbox(IEmailSender):
    def __init__(self):
        self.sent = []

    def send(self, to, subject, body):
        self.sent.append((to, body))

    def code(self) -> str:
        return self.sent[-1][1].split("Ваш код: ")[1][:6]


@pytest.fixture
def outbox():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    SQLModel.metadata.create_all(engine)
    box = Outbox()
    with Session(engine) as session:
        limiter = SlidingWindowLimiter()
        app.dependency_overrides[get_session] = lambda: session
        app.dependency_overrides[get_login_limiter] = lambda: limiter
        app.dependency_overrides[get_email_sender] = lambda: box
        box.session = session
        yield box
    app.dependency_overrides = {}


def register(email=EMAIL) -> dict:
    r = client.post("/api/v1/auth/register", json={"email": email, "password": PASSWORD})
    assert r.status_code == 201, r.text
    return r.json()


def forgot(email=EMAIL):
    return client.post("/api/v1/auth/password/forgot", json={"email": email})


def reset(code, password=NEW_PASSWORD, email=EMAIL):
    return client.post("/api/v1/auth/password/reset", json={"email": email, "code": code, "new_password": password})


def login(password, email=EMAIL):
    return client.post("/api/v1/auth/login", json={"email": email, "password": password})


def test_code_resets_password_and_signs_in(outbox):
    register()
    assert forgot().status_code == 202
    assert outbox.sent[0][0] == EMAIL
    r = reset(outbox.code())
    assert r.status_code == 200 and r.json()["access_token"]
    assert login(NEW_PASSWORD).status_code == 200
    assert login(PASSWORD).status_code == 401


def test_unknown_email_gets_the_same_answer_and_no_mail(outbox):
    r = forgot("nobody@example.com")
    assert r.status_code == 202 and outbox.sent == []
    assert reset("123456", email="nobody@example.com").status_code == 400


def test_code_works_once(outbox):
    register()
    forgot()
    code = outbox.code()
    assert reset(code).status_code == 200
    assert reset(code, password="An0ther-Pass").status_code == 400


def test_wrong_codes_burn_the_code(outbox):
    register()
    forgot()
    code = outbox.code()
    wrong = "000000" if code != "000000" else "111111"
    for _ in range(MAX_ATTEMPTS):
        assert reset(wrong).status_code == 400
    assert reset(code).status_code == 400   # too many tries: even the right code is refused


def test_expired_code_is_refused(outbox):
    register()
    forgot()
    row = outbox.session.exec(select(PasswordResetCodeModel)).one()
    row.expires_at = datetime.now(timezone.utc) - timedelta(seconds=1)
    outbox.session.add(row)
    outbox.session.commit()
    assert reset(outbox.code()).status_code == 400


def test_reset_ends_old_sessions(outbox):
    tokens = register()
    forgot()
    assert reset(outbox.code()).status_code == 200
    me = client.get("/api/v1/users/me", headers={"Authorization": f"Bearer {tokens['access_token']}"})
    assert me.status_code == 401
    r = client.post("/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
    assert r.status_code == 401


def test_resend_is_throttled(outbox):
    register()
    forgot()
    forgot()
    assert len(outbox.sent) == 1


def test_weak_new_password_is_rejected(outbox):
    register()
    forgot()
    assert reset(outbox.code(), password="short").status_code == 422
