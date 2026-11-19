"""No pooled DB connection is held during a model call.
Runs on SQLite with a QueuePool and on PostgreSQL when configured."""
import asyncio
import time

import httpx
import pytest
from sqlmodel import Session, SQLModel, create_engine

from api_support import seed_budget, seed_user
from fakes import FakeAI
from postgres_support import pg_test_url, reset_schema
from app.core.database import get_session
from app.main import app
from app.presentation.api.dependencies import get_ai_service

MODEL_SECONDS = 1.5
POOL = dict(pool_size=2, max_overflow=0, pool_timeout=10)


class SlowModel(FakeAI):
    """Blocks its thread like a local model and records how many pooled connections were busy meanwhile."""

    def __init__(self, engine, **kwargs):
        super().__init__(**kwargs)
        self.engine = engine
        self.checked_out: list[int] = []

    def _think(self):
        self.checked_out.append(self.engine.pool.checkedout())
        time.sleep(MODEL_SECONDS)

    def predict_category(self, description, amount):
        self._think()
        return "WANTS"

    def extract_plan_actions(self, message, plan):
        self._think()
        return super().extract_plan_actions(message, plan)

    def narrate_plan(self, message, plan, applied, rejected):
        self._think()
        return "ok"

    def get_financial_advice(self, question, context):
        self._think()
        return "advice"


@pytest.fixture(params=["sqlite", "postgres"])
def engine(request, tmp_path):
    if request.param == "sqlite":
        eng = create_engine(f"sqlite:///{tmp_path / 'pool.db'}", connect_args={"check_same_thread": False,
                                                                             "timeout": 30}, **POOL)
    else:
        url = pg_test_url()
        if not url:
            pytest.skip("TEST_DATABASE_URL not set")
        eng = create_engine(url, **POOL)
        reset_schema(eng)
    SQLModel.metadata.create_all(eng)
    yield eng
    app.dependency_overrides = {}
    eng.dispose()


@pytest.fixture
def api(engine, monkeypatch):
    import app.main as main
    monkeypatch.setattr(main, "_database_reachable", lambda: True)
    with Session(engine) as session:
        headers = seed_user(session)
        seed_budget(session)

    def per_request_session():
        with Session(engine) as session:
            yield session

    app.dependency_overrides[get_session] = per_request_session
    return headers


def _use(model):
    app.dependency_overrides[get_ai_service] = lambda: model


def _client():
    return httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test", timeout=60)


def test_the_connection_is_back_in_the_pool_while_the_model_categorises(engine, api):
    model = SlowModel(engine)
    _use(model)

    async def go():
        async with _client() as c:
            return await c.post("/api/v1/transactions/", headers=api,
                                json={"type": "EXPENSE", "amount": 10, "description": "Cinema"})

    created = asyncio.run(go())
    assert created.status_code == 201 and created.json()["category"] == "WANTS"
    assert model.checked_out == [0]


def test_the_plan_chat_and_the_advisor_hold_no_connection_while_the_model_thinks(engine, api):
    model = SlowModel(engine, actions=[{"type": "add_obligation", "name": "Інтернет", "amount": 300}])
    _use(model)

    async def go():
        async with _client() as c:
            chat = await c.post("/api/v1/plan/chat", headers=api, json={"message": "додай платіж інтернет 300"})
            advice = await c.post("/api/v1/advisor/advice", headers=api, json={"question": "Як мені заощадити?"})
            return chat, advice

    chat, advice = asyncio.run(go())
    assert chat.status_code == 200, chat.text
    assert chat.json()["applied"] == [{"type": "add_obligation", "name": "Інтернет", "amount": 300.0}]
    assert advice.status_code == 200, advice.text
    # extraction, narration (a chatty "buddy" or a plain question narrates; a confirmation may skip it), advice
    assert model.checked_out and set(model.checked_out) == {0}


def test_fifteen_slow_model_calls_do_not_drain_the_pool(engine, api):
    """15 parallel slow model calls with a 2-connection pool: GET /users/me still answers at once."""
    model = SlowModel(engine)
    _use(model)

    async def go():
        async with _client() as c:
            started = time.perf_counter()
            posts = [asyncio.create_task(c.post("/api/v1/transactions/", headers=api,
                                                json={"type": "EXPENSE", "amount": 10 + i, "description": f"N{i}"}))
                     for i in range(15)]
            await asyncio.sleep(0.5)        # every request is waiting for the model
            me = await c.get("/api/v1/users/me", headers=api)
            me_seconds = time.perf_counter() - started
            done = await asyncio.gather(*posts)
            return me, me_seconds, done

    me, me_seconds, done = asyncio.run(go())
    assert [r.status_code for r in done] == [201] * 15
    assert me.status_code == 200
    assert me_seconds < MODEL_SECONDS, f"/users/me answered only after {me_seconds:.2f}s"
    assert len(model.checked_out) == 15
