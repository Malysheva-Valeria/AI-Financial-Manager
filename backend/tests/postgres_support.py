"""Opt-in tests against a real PostgreSQL (the production database), next to the default in-memory SQLite.

    TEST_DATABASE_URL=postgresql://user:pass@localhost:5432/finance_test pytest tests/

The database is wiped for every test, so it must be disposable: its name has to contain "test".
"""
import os

from sqlalchemy import text
from sqlalchemy.engine import Engine, make_url


def test_database_url() -> str | None:
    url = os.environ.get("TEST_DATABASE_URL")
    if url and "test" not in (make_url(url).database or ""):
        raise RuntimeError("TEST_DATABASE_URL must point at a disposable database whose name contains 'test'")
    return url


def reset_schema(engine: Engine) -> None:
    with engine.begin() as conn:
        conn.execute(text("DROP SCHEMA public CASCADE"))
        conn.execute(text("CREATE SCHEMA public"))
