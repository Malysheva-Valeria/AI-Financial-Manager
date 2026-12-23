"""Application settings (Pydantic Settings)."""
from typing import List, Optional
from pydantic_settings import BaseSettings, SettingsConfigDict
from cryptography.fernet import Fernet
from pydantic import field_validator, model_validator


AI_PROVIDERS = ("ollama", "none")
_PLACEHOLDER_SECRETS = {"changeme", "secret", "your-secret-key", "change-me", "supersecret", "password"}
# Publicly known keys that must never be used in production.
_PUBLIC_SECRETS = {
    "ci-only-secret-key-not-used-in-production",
    "zdkBmr5BlOBWRQH07sYgXMi-vmcYyr8xAe0oQbzdkyg=",
    "your_secret_key_here_use_openssl_rand_hex_32",
    "your_fernet_key_here",
}
_PLACEHOLDER_MARKERS = ("ci-only", "not-used-in-production", "your_", "your-", "changeme", "change-me", "placeholder")


def _known_or_placeholder(value: str) -> bool:
    v = (value or "").strip().lower()
    return v in _PLACEHOLDER_SECRETS or v in {k.lower() for k in _PUBLIC_SECRETS} or any(m in v for m in _PLACEHOLDER_MARKERS)


class Settings(BaseSettings):
    """Application settings loaded from environment variables."""

    model_config = SettingsConfigDict(
        # Try project root (..) first for local dev, then current dir for Docker
        env_file=("../.env", ".env"),
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore"
    )

    # Application
    app_name: str = "AI Financial Manager"
    app_version: str = "1.0.0"
    debug: bool = False
    environment: str = "production"
    api_v1_str: str = "/api/v1"
    # Public HTTPS address of this API as the bank sees it (the Funnel or domain). Needed to register the Monobank
    # webhook, which pushes new transactions to us; left empty, transactions arrive only through manual sync.
    public_base_url: str = ""

    # Database
    db_user: str
    db_pass: str
    db_name: str
    db_host: str = "db"
    db_port: int = 5432
    # Per worker process. Total connections = workers x (pool + overflow) must stay below Postgres'
    # max_connections (100 by default): 4 workers x 15 = 60.
    db_pool_size: int = 5
    db_max_overflow: int = 10
    app_timezone: str = "Europe/Kyiv"  # calendar for "today" and days left (the server clock is UTC)
    sql_echo: bool = False   # logs every statement WITH its parameters (emails, amounts): never in production

    # Security
    secret_key: str
    algorithm: str = "HS256"
    access_token_expire_minutes: int = 30
    refresh_token_expire_days: int = 30
    encryption_key: str

    # Third Party APIs
    # Which model writes the advisor's words: "ollama" (a local model, no account) or "none" (rules only).
    ai_provider: str = "ollama"
    ollama_url: str = "http://host.docker.internal:11434"   # Ollama on the host Mac, seen from the container
    ollama_model: str = "gemma3:4b"
    ollama_timeout_seconds: float = 60.0
    monobank_api_url: str = "https://api.monobank.ua"

    # Redis (category cache / model-call limit for the advisor)
    redis_host: str = "localhost"
    redis_port: int = 6379

    # Push notifications via APNs (optional — inactive unless key id, team id, bundle id and key are set)
    apns_key_id: Optional[str] = None
    apns_team_id: Optional[str] = None
    apns_bundle_id: Optional[str] = None
    apns_key_path: Optional[str] = None       # path to the .p8 AuthKey file
    apns_key: Optional[str] = None            # or the key contents (for secret managers); wins over path
    apns_use_sandbox: bool = True
    notification_language: str = "uk"          # "uk" or "en" — language of push texts             # development builds use the sandbox endpoint

    # CORS
    # Browsers only: the iOS app is not subject to CORS. Empty means no browser origin is allowed.
    cors_origins: List[str] = []

    # Rate limiting (per signed-in user, per IP for /auth; in-memory; see presentation/middleware/rate_limiter.py)
    rate_limit_enabled: bool = True
    rate_limit_per_minute: int = 120        # all API calls
    registration_enabled: bool = True       # false closes POST /auth/register (existing users can still sign in)
    login_attempts_per_minute: int = 8      # per account (email), on top of the per-IP limit on /auth
    auth_rate_limit_per_minute: int = 10    # login / register / refresh: brute-force protection

    # Email for password reset codes (optional). Without SMTP the code is only written to the log,
    # and only when password_reset_log_codes is true (local development).
    smtp_host: Optional[str] = None
    smtp_port: int = 587               # 587 STARTTLS, 465 SSL
    smtp_user: Optional[str] = None
    smtp_password: Optional[str] = None
    smtp_from: Optional[str] = None    # defaults to smtp_user
    password_reset_log_codes: bool = False

    # Error tracking (optional — inactive unless set; see app/main.py)
    sentry_dsn: Optional[str] = None

    @property
    def database_url(self) -> str:
        """Construct PostgreSQL connection URL."""
        return f"postgresql://{self.db_user}:{self.db_pass}@{self.db_host}:{self.db_port}/{self.db_name}"

    @field_validator("cors_origins", mode="before")
    @classmethod
    def parse_cors_origins(cls, v):
        """Parse CORS origins from string or list."""
        if isinstance(v, str):
            # Handle JSON string from .env
            import json
            try:
                return json.loads(v)
            except json.JSONDecodeError:
                # Handle comma-separated string
                return [origin.strip() for origin in v.split(",")]
        return v


    @field_validator("ai_provider")
    @classmethod
    def known_ai_provider(cls, v: str) -> str:
        """Reject unknown AI providers instead of silently disabling the model."""
        v = (v or "").strip().lower()
        if v not in AI_PROVIDERS:
            raise ValueError(f"AI_PROVIDER must be one of {', '.join(AI_PROVIDERS)}")
        return v

    @model_validator(mode="after")
    def refuse_unsafe_production_config(self):
        """Fail at startup, loudly, rather than run production with a development configuration."""
        if self.environment.strip().lower() != "production":
            return self
        problems = []
        if self.debug:
            problems.append("DEBUG must be false (it exposes error details and the API docs)")
        if self.sql_echo:
            problems.append("SQL_ECHO must be false (statements are logged with personal data)")
        if len(self.secret_key) < 32 or _known_or_placeholder(self.secret_key):
            problems.append("SECRET_KEY must be a random string of at least 32 characters (openssl rand -hex 32), "
                            "not a placeholder or the public CI key")
        if "*" in self.cors_origins:
            problems.append("CORS_ORIGINS must not contain '*'")
        if any("yourapp.com" in origin for origin in self.cors_origins):
            problems.append("CORS_ORIGINS still contains the placeholder yourapp.com")
        try:
            Fernet(self.encryption_key)
            if _known_or_placeholder(self.encryption_key):
                raise ValueError("public key")
        except (ValueError, TypeError):
            problems.append("ENCRYPTION_KEY must be a Fernet key (Fernet.generate_key()), not the public CI key")
        if problems:
            raise ValueError("Unsafe production configuration: " + "; ".join(problems))
        return self


# Singleton instance
settings = Settings()