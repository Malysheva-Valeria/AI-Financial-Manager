"""The Alembic migrations, applied to an empty PostgreSQL, produce exactly the schema the models describe."""
import os
import subprocess
import sys
from pathlib import Path

import pytest
from postgres_support import reset_schema, pg_test_url
from sqlalchemy import create_engine, inspect
from sqlalchemy.engine import make_url

BACKEND = Path(__file__).resolve().parents[2]


@pytest.fixture
def migrated_url():
    url = pg_test_url()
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
    assert {"users", "transactions", "budgets", "obligations", "goals", "device_tokens", "refresh_tokens"} <= tables

    check = _alembic(migrated_url, "check")
    assert check.returncode == 0, check.stdout[-800:] + check.stderr[-800:]


def test_downgrade_to_base_and_back_up_again(migrated_url):
    """Full upgrade/downgrade cycle and alembic check."""
    for args in (("upgrade", "head"), ("downgrade", "base"), ("upgrade", "head"), ("check",)):
        result = _alembic(migrated_url, *args)
        assert result.returncode == 0, f"{args}: " + result.stdout[-400:] + result.stderr[-800:]


def test_amounts_become_sizes_and_the_check_is_positive(migrated_url):
    """Bank expenses become positive amounts; downgrade restores the sign."""
    from sqlalchemy import text
    from sqlalchemy.exc import IntegrityError

    assert _alembic(migrated_url, "upgrade", "a7d1e5f6b9c0").returncode == 0
    engine = create_engine(migrated_url)
    with engine.begin() as conn:
        conn.execute(text("INSERT INTO users (id, email, password_hash, tracking_mode, cash_reminder_enabled, "
                          "is_premium, advisor_tone, created_at, updated_at) VALUES (1, 'a@b.c', :h, 'MANUAL', "
                          "false, false, 'ACCOUNTANT', now(), now())"), {"h": "x" * 60})
        conn.execute(text("INSERT INTO transactions (user_id, amount, currency, description, category, "
                          "transaction_type, source, is_ai_categorized, payment_method, transaction_date, "
                          "mono_transaction_id, created_at) VALUES (1, -95.00, 'UAH', 'Shop', 'NEEDS', 'EXPENSE', "
                          "'MONOBANK', false, 'CARD', current_date, 'm-1', now())"))
    try:
        assert _alembic(migrated_url, "upgrade", "head").returncode == 0
        with engine.connect() as conn:
            assert conn.execute(text("SELECT amount FROM transactions")).scalar_one() == 95
        with pytest.raises(IntegrityError):
            with engine.begin() as conn:
                conn.execute(text("UPDATE transactions SET amount = 0"))
        assert _alembic(migrated_url, "downgrade", "a7d1e5f6b9c0").returncode == 0
        with engine.connect() as conn:
            assert conn.execute(text("SELECT amount FROM transactions")).scalar_one() == -95
    finally:
        engine.dispose()
