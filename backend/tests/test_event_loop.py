"""Blocking work (model, bcrypt, DB) must not block the event loop."""
import asyncio
import time

import httpx
import pytest
from sqlmodel import Session

from api_support import memory_engine, seed_user
from fakes import FakeAI
from app.core.database import get_session
from app.main import app
from app.infrastructure.security.password_hasher import BcryptPasswordHasher
from app.presentation.api.dependencies import get_ai_service, get_password_hasher

MODEL_SECONDS = 1.5


class SlowModel(FakeAI):
    def predict_category(self, description, amount):
        time.sleep(MODEL_SECONDS)   # what a local model does: block its thread
        return "WANTS"


@pytest.fixture
def api(monkeypatch):
    import app.main as main
    monkeypatch.setattr(main, "_database_reachable", lambda: True)
    engine = memory_engine()

    def per_request_session():   # requests run in parallel threads: each gets its own session
        with Session(engine) as session:
            yield session

    with Session(engine) as session:
        headers = seed_user(session)
    app.dependency_overrides[get_session] = per_request_session
    app.dependency_overrides[get_ai_service] = lambda: SlowModel()
    yield headers
    app.dependency_overrides = {}
    engine.dispose()


def test_health_answers_while_the_model_categorises_a_transaction(api):
    async def scenario():
        transport = httpx.ASGITransport(app=app)
        async with httpx.AsyncClient(transport=transport, base_url="http://test") as c:
            started = time.perf_counter()
            create = asyncio.create_task(c.post("/api/v1/transactions/", headers=api,
                                                json={"type": "EXPENSE", "amount": 10, "description": "Cinema"}))
            await asyncio.sleep(0.3)   # the model call is under way (a blocked loop also delays this wake-up)
            health = await c.get("/health")
            health_seconds = time.perf_counter() - started   # measured from the start of the request
            created = await create
            return health, health_seconds, created, time.perf_counter() - started

    health, health_seconds, created, total = asyncio.run(scenario())
    assert created.status_code == 201 and created.json()["category"] == "WANTS"
    assert total >= MODEL_SECONDS                 # the model call really was slow
    assert health.status_code == 200
    # ...and did not block it: /health answered at ~0.3 s, long before the model finished
    assert health_seconds < MODEL_SECONDS - 0.5, f"/health answered only after {health_seconds:.2f}s"


class SlowHasher(BcryptPasswordHasher):
    """bcrypt is CPU-bound and takes ~0.25 s; here it takes as long as the model, so a blocked loop is obvious."""

    def verify(self, plain_password, hashed_password):
        time.sleep(MODEL_SECONDS)
        return super().verify(plain_password, hashed_password)


def test_health_answers_while_a_sign_in_checks_the_password(api):
    """Login must run bcrypt off the event loop."""
    app.dependency_overrides[get_password_hasher] = lambda: SlowHasher()

    async def scenario():
        transport = httpx.ASGITransport(app=app)
        async with httpx.AsyncClient(transport=transport, base_url="http://test") as c:
            registered = await c.post("/api/v1/auth/register",
                                      json={"email": "second@example.com", "password": "Str0ng-Password1"})
            assert registered.status_code == 201, registered.text
            started = time.perf_counter()
            login = asyncio.create_task(c.post("/api/v1/auth/login",
                                               json={"email": "second@example.com", "password": "Str0ng-Password1"}))
            await asyncio.sleep(0.3)
            health = await c.get("/health")
            health_seconds = time.perf_counter() - started
            return await login, health, health_seconds

    login, health, health_seconds = asyncio.run(scenario())
    assert login.status_code == 200 and health.status_code == 200
    assert health_seconds < MODEL_SECONDS - 0.5, f"/health answered only after {health_seconds:.2f}s"
