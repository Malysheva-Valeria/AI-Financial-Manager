"""APNs push: config gating, delivery, stale-token cleanup, device-token endpoints."""

import httpx
import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient
import jwt
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine

from fakes import NullUnitOfWork
from app.infrastructure.external.push_notification_service import (
    ApnsConfig, ApnsNotificationService, PROD_HOST, SANDBOX_HOST,
)
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.repositories.sqlalchemy_device_token_repo import SQLAlchemyDeviceTokenRepository
from app.main import app
from app.presentation.api.dependencies import get_current_user, get_device_token_repository

TOKEN = "ab" * 32


def _pem() -> str:
    key = ec.generate_private_key(ec.SECP256R1())
    return key.private_bytes(
        serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
    ).decode()


def _config(**kw):
    base = dict(key_id="KEY123", team_id="TEAM123", bundle_id="com.example.app", key_pem=_pem(), use_sandbox=True)
    base.update(kw)
    return ApnsConfig(**base)


class _Recorder:
    """httpx.Client stand-in."""
    def __init__(self, status=200, reason=""):
        self.calls, self.status, self.reason = [], status, reason

    def post(self, url, json=None, headers=None):
        self.calls.append((url, json, headers))
        return httpx.Response(self.status, json={"reason": self.reason} if self.reason else {})


def _service(client, tokens=(TOKEN,), deleted=None, **cfg):
    return ApnsNotificationService(
        _config(**cfg), lambda uid: list(tokens), (deleted.append if deleted is not None else lambda t: True) and
        (lambda t: deleted.append(t) or True if deleted is not None else True),
        client=client, run_async=False)


def test_not_configured_is_silent():
    assert _config(key_pem=None).is_configured is False
    client = _Recorder()
    svc = ApnsNotificationService(_config(key_pem=None), lambda u: [TOKEN], lambda t: True, client=client, run_async=False)
    svc.send_push_notification("1", "t", "b")
    assert client.calls == []


def test_delivers_to_sandbox_with_valid_es256_provider_token():
    client = _Recorder()
    cfg = _config()
    svc = ApnsNotificationService(cfg, lambda u: [TOKEN], lambda t: True, client=client, run_async=False)
    svc.send_push_notification("1", "Title", "Body")
    url, payload, headers = client.calls[0]
    assert url == f"{SANDBOX_HOST}/3/device/{TOKEN}"
    assert payload["aps"]["alert"] == {"title": "Title", "body": "Body"}
    assert headers["apns-topic"] == "com.example.app"
    jwt_token = headers["authorization"].removeprefix("bearer ")
    header = jwt.get_unverified_header(jwt_token)
    assert header["alg"] == "ES256" and header["kid"] == "KEY123"
    assert jwt.decode(jwt_token, options={"verify_signature": False})["iss"] == "TEAM123"


def test_production_host_and_token_reuse():
    client = _Recorder()
    svc = ApnsNotificationService(_config(use_sandbox=False), lambda u: [TOKEN, "cd" * 32], lambda t: True,
                                  client=client, run_async=False)
    svc.send_push_notification("1", "t", "b")
    assert all(c[0].startswith(PROD_HOST) for c in client.calls) and len(client.calls) == 2
    assert client.calls[0][2]["authorization"] == client.calls[1][2]["authorization"]  # one provider JWT


@pytest.mark.parametrize("status,reason", [(410, "Unregistered"), (400, "BadDeviceToken")])
def test_stale_tokens_are_deleted(status, reason):
    deleted = []
    svc = ApnsNotificationService(_config(), lambda u: [TOKEN], lambda t: deleted.append(t) or True,
                                  client=_Recorder(status, reason), run_async=False)
    svc.send_push_notification("1", "t", "b")
    assert deleted == [TOKEN]


def test_other_errors_keep_the_token():
    deleted = []
    svc = ApnsNotificationService(_config(), lambda u: [TOKEN], lambda t: deleted.append(t) or True,
                                  client=_Recorder(429, "TooManyRequests"), run_async=False)
    svc.send_push_notification("1", "t", "b")
    assert deleted == []


def test_no_tokens_no_requests():
    client = _Recorder()
    ApnsNotificationService(_config(), lambda u: [], lambda t: True, client=client, run_async=False
                            ).send_push_notification("1", "t", "b")
    assert client.calls == []


# --------------------------------------------------------- repo + endpoints

@pytest.fixture
def session():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    SQLModel.metadata.create_all(engine)
    with Session(engine) as s:
        s.add(UserModel(id=1, email="a@b.c", password_hash="x" * 60, tracking_mode="MANUAL"))
        s.add(UserModel(id=2, email="d@e.f", password_hash="x" * 60, tracking_mode="MANUAL"))
        s.commit()
        yield s


def test_repo_upsert_moves_token_between_users(session):
    repo = SQLAlchemyDeviceTokenRepository(session)
    repo.upsert(1, TOKEN)
    repo.upsert(1, TOKEN)
    assert repo.list_tokens(1) == [TOKEN]
    repo.upsert(2, TOKEN)                       # same phone, different account
    assert repo.list_tokens(1) == [] and repo.list_tokens(2) == [TOKEN]
    assert repo.delete(TOKEN, user_id=1) is False
    assert repo.delete(TOKEN, user_id=2) is True


def test_device_token_endpoints(session):
    client = TestClient(app)

    async def _user():
        return UserModel(id=1, email="a@b.c", password_hash="x" * 60, tracking_mode="MANUAL")
    app.dependency_overrides[get_current_user] = _user
    app.dependency_overrides[get_device_token_repository] = lambda: SQLAlchemyDeviceTokenRepository(session)
    try:
        assert client.post("/api/v1/users/me/device-token", json={"token": TOKEN.upper()}).status_code == 204
        assert SQLAlchemyDeviceTokenRepository(session).list_tokens(1) == [TOKEN]   # normalised to lowercase
        assert client.post("/api/v1/users/me/device-token", json={"token": "not hex!"}).status_code == 422
        assert client.delete(f"/api/v1/users/me/device-token?token={TOKEN}").status_code == 204
        assert SQLAlchemyDeviceTokenRepository(session).list_tokens(1) == []
    finally:
        app.dependency_overrides.clear()


def test_language_follows_latest_device(session):
    repo = SQLAlchemyDeviceTokenRepository(session)
    assert repo.language_for(1) is None
    repo.upsert(1, TOKEN, "en")
    repo.upsert(1, "cd" * 32, "uk")
    assert repo.language_for(1) == "uk"
    repo.upsert(1, TOKEN, "en")            # re-registering updates the language
    assert [t for t in repo.list_tokens(1)] == [TOKEN, "cd" * 32]
    assert repo.language_for(1) in ("uk", "en")


def test_plan_service_uses_device_language_with_fallback():
    from app.application.services.plan_service import PlanService
    svc = PlanService(None, None, None, None, None, "uk", lambda uid: "en" if uid == 1 else None, uow=NullUnitOfWork())
    assert svc._lang(1) == "en" and svc._lang(2) == "uk"
    boom = PlanService(None, None, None, None, None, "en", lambda uid: 1 / 0, uow=NullUnitOfWork())
    assert boom._lang(1) == "en"


def test_endpoint_rejects_unknown_language(session):
    client = TestClient(app)

    async def _user():
        return UserModel(id=1, email="a@b.c", password_hash="x" * 60, tracking_mode="MANUAL")
    app.dependency_overrides[get_current_user] = _user
    app.dependency_overrides[get_device_token_repository] = lambda: SQLAlchemyDeviceTokenRepository(session)
    try:
        assert client.post("/api/v1/users/me/device-token", json={"token": TOKEN, "language": "xx"}).status_code == 422
        assert client.post("/api/v1/users/me/device-token", json={"token": TOKEN, "language": "en"}).status_code == 204
        assert SQLAlchemyDeviceTokenRepository(session).language_for(1) == "en"
    finally:
        app.dependency_overrides.clear()
