"""Production safety: configuration is validated at startup, /health tells the truth, secrets stay out of logs."""
import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError
from sqlalchemy import create_engine
from sqlalchemy.pool import StaticPool

import app.main as main
from app.core.config import Settings
from app.shared.helpers import mask_path
from app.shared.logger import REDACTED, redact_sensitive

BASE = dict(db_user="u", db_pass="p", db_name="n", secret_key="k" * 40,
            encryption_key="M3n0aG7ZbXl9n5bHq1F2c3VYb2p1c3RhdGVzdDEyMzQ=")   # a valid Fernet key


@pytest.fixture(autouse=True)
def clean_environment(monkeypatch):
    """Other tests load the developer's .env into os.environ (DEBUG=True, ENVIRONMENT=development): ignore it here."""
    for name in ("DEBUG", "SQL_ECHO", "ENVIRONMENT", "CORS_ORIGINS", "DB_POOL_SIZE", "DB_MAX_OVERFLOW", "SECRET_KEY"):
        monkeypatch.delenv(name, raising=False)


def settings(**overrides) -> Settings:
    return Settings(_env_file=None, **{**BASE, **overrides})


class TestProductionConfigIsValidated:
    def test_a_sound_production_config_is_accepted(self):
        cfg = settings(environment="production", cors_origins=["https://app.example.com"])
        assert cfg.debug is False and cfg.sql_echo is False

    @pytest.mark.parametrize("override, message", [
        ({"debug": True}, "DEBUG"),
        ({"sql_echo": True}, "SQL_ECHO"),
        ({"secret_key": "short"}, "SECRET_KEY"),
        ({"secret_key": "changeme"}, "SECRET_KEY"),
        ({"cors_origins": ["*"]}, "CORS_ORIGINS"),
        ({"cors_origins": ["https://yourapp.com"]}, "placeholder"),
        ({"encryption_key": "not-a-fernet-key"}, "ENCRYPTION_KEY"),   # validated at startup
    ])
    def test_unsafe_production_settings_stop_the_app_from_starting(self, override, message):
        with pytest.raises(ValidationError, match=message):
            settings(environment="production", **override)

    @pytest.mark.parametrize("provider", ["gemini", "olama", ""])
    def test_an_unknown_ai_provider_stops_the_app_in_any_environment(self, provider):
        """Unknown AI provider is rejected."""
        with pytest.raises(ValidationError, match="AI_PROVIDER"):
            settings(environment="development", ai_provider=provider)

    def test_ai_provider_is_case_insensitive(self):
        assert settings(environment="development", ai_provider="Ollama").ai_provider == "ollama"

    def test_every_problem_is_reported_at_once(self):
        with pytest.raises(ValidationError) as exc:
            settings(environment="production", debug=True, secret_key="x")
        assert "DEBUG" in str(exc.value) and "SECRET_KEY" in str(exc.value)

    def test_development_may_be_relaxed(self):
        cfg = settings(environment="development", debug=True, secret_key="dev", cors_origins=["*"])
        assert cfg.debug is True

    def test_safe_defaults(self):
        cfg = settings(environment="development")
        assert cfg.cors_origins == [] and cfg.sql_echo is False
        assert cfg.db_pool_size + cfg.db_max_overflow <= 25     # x 4 workers stays under Postgres' 100 connections


class TestHealth:
    def test_healthy_when_the_database_answers(self, monkeypatch):
        monkeypatch.setattr(main, "engine", create_engine("sqlite://", poolclass=StaticPool))
        monkeypatch.setattr(main.settings, "debug", False)
        response = TestClient(main.app).get("/health")
        assert response.status_code == 200
        body = response.json()
        assert body["status"] == "healthy" and body["database"] == {"status": "connected"}   # no host

    def test_503_when_the_database_is_down(self, monkeypatch):
        monkeypatch.setattr(main, "engine", create_engine("postgresql://u:p@127.0.0.1:1/none", connect_args={"connect_timeout": 1}))
        response = TestClient(main.app).get("/health")
        assert response.status_code == 503
        assert response.json()["status"] == "unhealthy" and response.json()["database"]["status"] == "unreachable"

    def test_the_database_host_is_shown_only_in_debug(self, monkeypatch):
        monkeypatch.setattr(main, "engine", create_engine("sqlite://", poolclass=StaticPool))
        monkeypatch.setattr(main.settings, "debug", True)
        assert "host" in TestClient(main.app).get("/health").json()["database"]


class TestSecretsStayOutOfLogs:
    def test_webhook_secret_is_masked_in_paths(self):
        assert mask_path("/api/v1/webhooks/monobank/abcdef0123456789") == "/api/v1/webhooks/monobank/***"
        assert mask_path("/api/v1/transactions/5") == "/api/v1/transactions/5"

    def test_sensitive_fields_are_redacted(self):
        event = {"event": "login", "email": "a@b.c", "password": "hunter2", "mono_token": "t", "webhook_hash": "h",
                 "Authorization": "Bearer x", "api_key": "k", "status": 200}
        cleaned = redact_sensitive(None, "info", dict(event))
        assert cleaned["event"] == "login" and cleaned["email"] == "a@b.c" and cleaned["status"] == 200
        assert all(cleaned[k] == REDACTED for k in ("password", "mono_token", "webhook_hash", "Authorization", "api_key"))


def test_database_errors_never_carry_query_parameters():
    from app.core.database import engine
    assert engine.hide_parameters is True


def test_an_unknown_email_still_costs_a_password_check():
    from app.application.dto.auth_dto import LoginUserDTO
    from app.application.use_cases.auth.login_user import LoginUserUseCase

    class Users:
        def get_by_email(self, email):
            return None

    class Hasher:
        calls = 0

        def verify(self, password, hashed):
            Hasher.calls += 1
            assert hashed.startswith("$2b$12$")
            return False

    assert LoginUserUseCase(Users(), Hasher()).execute(LoginUserDTO(email="ghost@example.com", password="x")) is None
    assert Hasher.calls == 1
