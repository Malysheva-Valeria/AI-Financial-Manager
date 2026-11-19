"""Optional tests against PostgreSQL via TEST_DATABASE_URL.
The database is wiped per test, so its name must contain "test"."""
import os

from sqlalchemy import text
from sqlalchemy.engine import Engine, make_url


def pg_test_url() -> str | None:
    url = os.environ.get("TEST_DATABASE_URL")
    if url and "test" not in (make_url(url).database or ""):
        raise RuntimeError("TEST_DATABASE_URL must point at a disposable database whose name contains 'test'")
    return url


def reset_schema(engine: Engine) -> None:
    with engine.begin() as conn:
        conn.execute(text("DROP SCHEMA public CASCADE"))
        conn.execute(text("CREATE SCHEMA public"))
