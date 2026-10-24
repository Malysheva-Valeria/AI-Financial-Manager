"""The Alembic migrations, applied to an empty PostgreSQL, produce exactly the schema the models describe."""
import os
import subprocess
import sys
from pathlib import Path

import pytest
from postgres_support import reset_schema, test_database_url
from sqlalchemy import create_engine, inspect
from sqlalchemy.engine import make_url

BACKEND = Path(__file__).resolve().parents[2]


@pytest.fixture
def migrated_url():
    url = test_database_url()
    if not url:
        pytest.skip("TEST_DATABASE_URL not set")
    engine = create_engine(url)
    reset_schema(engine)
    engine.dispose()
    return url


def _alembic(url: str, *args: str) -> subprocess.CompletedProcess:
    parsed = make_url(url)
    env = {
        **os.environ,
        "DB_HOST": parsed.host or "localhost", "DB_PORT": str(parsed.port or 5432),
        "DB_USER": parsed.username or "", "DB_PASS": parsed.password or "", "DB_NAME": parsed.database,
        "DATABASE_URL": url,
    }
    return subprocess.run([sys.executable, "-m", "alembic", *args], cwd=BACKEND, env=env,
                          capture_output=True, text=True, timeout=120)


def test_upgrade_head_then_no_drift_between_models_and_migrations(migrated_url):
    upgrade = _alembic(migrated_url, "upgrade", "head")
    assert upgrade.returncode == 0, upgrade.stderr[-800:]

    engine = create_engine(migrated_url)
    tables = set(inspect(engine).get_table_names())
    engine.dispose()
    assert {"users", "transactions", "budgets", "obligations", "goals", "device_tokens"} <= tables

    check = _alembic(migrated_url, "check")
    assert check.returncode == 0, check.stdout[-800:] + check.stderr[-800:]
