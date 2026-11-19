"""The real API on an in-memory SQLite database, for end-to-end tests of one request at a time."""
from datetime import date, timedelta
from decimal import Decimal

from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine

from app.infrastructure.persistence.budget_model import BudgetModel
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.security.jwt_handler import JwtTokenService
from app.shared.helpers import today as local_today

security = JwtTokenService()


def memory_engine():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    SQLModel.metadata.create_all(engine)
    return engine


def seed_user(session: Session, user_id: int = 1, **fields) -> dict:
    """A user and the Authorization header of a fresh access token."""
    session.add(UserModel(id=user_id, email=f"user{user_id}@example.com", password_hash="x" * 60, **fields))
    session.commit()
    return {"Authorization": f"Bearer {security.create_access_token(user_id)}"}


def month_bounds(day: date | None = None) -> tuple[date, date]:
    day = day or local_today()
    start = day.replace(day=1)
    end = (start + timedelta(days=32)).replace(day=1) - timedelta(days=1)
    return start, end


def seed_budget(session: Session, user_id: int = 1, income="30000", needs=None, wants=None, savings=None,
                currency="UAH") -> BudgetModel:
    income = Decimal(income)
    start, end = month_bounds()
    budget = BudgetModel(
        user_id=user_id, monthly_income=income, currency=currency,
        needs_allocated=Decimal(needs) if needs is not None else income * Decimal("0.5"),
        wants_allocated=Decimal(wants) if wants is not None else income * Decimal("0.3"),
        savings_allocated=Decimal(savings) if savings is not None else income * Decimal("0.2"),
        period_start_date=start, period_end_date=end,
    )
    session.add(budget)
    session.commit()
    session.refresh(budget)
    return budget
