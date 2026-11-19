"""Database engine and session dependency."""
from sqlmodel import create_engine, Session, SQLModel
from typing import Generator
from app.core.config import settings

# Create engine with connection pooling
engine = create_engine(
    settings.database_url,
    echo=settings.sql_echo,  # statements are logged with their parameters: opt-in only
    pool_pre_ping=True,  # Verify connections before using
    hide_parameters=not settings.debug,  # error messages and logs never carry emails, amounts, descriptions
    pool_size=settings.db_pool_size,
    max_overflow=settings.db_max_overflow,
)


def create_db_and_tables():
    """Create all database tables. Used for testing and initial setup."""
    SQLModel.metadata.create_all(engine)


def get_session() -> Generator[Session, None, None]:
    """FastAPI dependency yielding a DB session."""
    with Session(engine) as session:
        yield session