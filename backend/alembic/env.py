"""Alembic environment for SQLModel."""
from pathlib import Path
from logging.config import fileConfig

from sqlalchemy import engine_from_config
from sqlalchemy import pool

from alembic import context

# Load .env from the project root (one level above backend/) so that
# running `alembic` locally (outside Docker) also picks up credentials.
_root_env = Path(__file__).resolve().parents[2] / ".env"
if _root_env.exists():
    from dotenv import load_dotenv
    load_dotenv(_root_env, override=False)

# Import app settings and models (must come after the .env loading above,
# since Settings() reads env vars at import time)
from app.core.config import settings  # noqa: E402
from app.core.database import SQLModel  # noqa: E402

# Import all models to register with metadata (without this, autogenerate sees an empty
# schema and would emit DROP TABLE for everything)
import app.infrastructure.persistence  # noqa: E402,F401

# this is the Alembic Config object, which provides
# access to the values within the .ini file in use.
config = context.config

# Override sqlalchemy.url with app settings (for Docker)
config.set_main_option("sqlalchemy.url", settings.database_url)

# Interpret the config file for Python logging.
# This line sets up loggers basically.
if config.config_file_name is not None:
    fileConfig(config.config_file_name)

# add your model's MetaData object here
# for 'autogenerate' support
target_metadata = SQLModel.metadata



def run_migrations_offline() -> None:
    """Run migrations without a DB connection (SQL output)."""
    url = config.get_main_option("sqlalchemy.url")
    context.configure(
        url=url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
        compare_type=True,  # Detect type changes
        compare_server_default=True,  # Detect default value changes
    )

    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    """Run migrations against a live connection."""
    connectable = engine_from_config(
        config.get_section(config.config_ini_section, {}),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )

    with connectable.connect() as connection:
        context.configure(
            connection=connection,
            target_metadata=target_metadata,
            compare_type=True,  # Detect type changes
            compare_server_default=True,  # Detect default value changes
        )

        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
