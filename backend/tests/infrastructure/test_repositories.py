"""Repositories speak domain entities: what goes in comes back as an entity, ORM rows never leak."""
from datetime import date, datetime, timezone
from decimal import Decimal

import pytest
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine

from postgres_support import reset_schema, pg_test_url
from app.domain.entities import Budget, Goal, Obligation, Transaction, User
from app.domain.value_objects import BudgetCategory, TrackingMode, TransactionType
from app.infrastructure.repositories.sqlalchemy_budget_repo import SQLAlchemyBudgetRepository
from app.infrastructure.repositories.sqlalchemy_device_token_repo import SQLAlchemyDeviceTokenRepository
from app.infrastructure.repositories.sqlalchemy_plan_repo import SQLAlchemyPlanRepository
from app.infrastructure.repositories.sqlalchemy_transaction_repo import SQLAlchemyTransactionRepository
from app.infrastructure.repositories.sqlalchemy_user_repo import SQLAlchemyUserRepository

HASH = "x" * 60


@pytest.fixture(params=["sqlite", "postgres"])
def session(request):
    """Every repository test runs on SQLite, and on PostgreSQL when TEST_DATABASE_URL is set."""
    if request.param == "sqlite":
        engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    else:
        url = pg_test_url()
        if not url:
            pytest.skip("TEST_DATABASE_URL not set")
        engine = create_engine(url)
        reset_schema(engine)
    SQLModel.metadata.create_all(engine)
    with Session(engine) as s:
        yield s
    engine.dispose()


@pytest.fixture
def user(session):
    return SQLAlchemyUserRepository(session).add(User(email="a@b.c", password_hash=HASH))


def _tx(user_id, **overrides):
    fields = dict(user_id=user_id, amount=Decimal("-100"), description="Coffee",
                  category=BudgetCategory.WANTS, transaction_type=TransactionType.EXPENSE,
                  transaction_date=date(2026, 10, 5))
    fields.update(overrides)
    return Transaction(**fields)


class TestUserRepository:
    def test_add_writes_the_generated_id_back_onto_the_entity(self, session):
        entity = User(email="a@b.c", password_hash=HASH)
        saved = SQLAlchemyUserRepository(session).add(entity)
        assert saved is entity and entity.id is not None

    def test_lookups_return_entities(self, session, user):
        repo = SQLAlchemyUserRepository(session)
        found = repo.get_by_email("a@b.c")
        assert isinstance(found, User) and found.id == user.id and found.tracking_mode is TrackingMode.MANUAL
        assert repo.get_by_email("nobody@b.c") is None

    def test_update_persists_changes(self, session, user):
        repo = SQLAlchemyUserRepository(session)
        user.tracking_mode, user.webhook_hash = TrackingMode.AUTO_MONO, "a" * 32
        repo.update(user)
        session.expire_all()
        stored = repo.get_by_webhook_hash("a" * 32)
        assert stored.id == user.id and stored.tracking_mode is TrackingMode.AUTO_MONO

    def test_update_of_a_missing_row_fails_loudly(self, session):
        ghost = User(email="g@b.c", password_hash=HASH, id=999)
        with pytest.raises(LookupError):
            SQLAlchemyUserRepository(session).update(ghost)

    def test_delete(self, session, user):
        repo = SQLAlchemyUserRepository(session)
        repo.delete(user.id)
        assert repo.get_by_email("a@b.c") is None


class TestTransactionRepository:
    def test_round_trip_and_soft_delete(self, session, user):
        repo = SQLAlchemyTransactionRepository(session)
        tx = repo.add(_tx(user.id))
        assert repo.get_by_id(tx.id, user.id).description == "Coffee"
        assert repo.get_by_id(tx.id, user.id + 1) is None          # other users' rows are invisible
        assert repo.delete(tx.id, user.id) is True
        assert repo.get_by_id(tx.id, user.id) is None and repo.count_by_user(user.id) == 0
        assert repo.delete(tx.id, user.id) is False

    def test_update_and_between(self, session, user):
        repo = SQLAlchemyTransactionRepository(session)
        tx = repo.add(_tx(user.id))
        tx.apply_user_edit(description="Latte")
        repo.update(tx)
        got = repo.get_by_user_between(user.id, date(2026, 10, 1), date(2026, 10, 31))
        assert [t.description for t in got] == ["Latte"]
        assert repo.get_by_user_between(user.id, date(2026, 11, 1), date(2026, 11, 30)) == []

    def test_dedup_by_mono_id_and_paging(self, session, user):
        repo = SQLAlchemyTransactionRepository(session)
        for i in range(3):
            repo.add(_tx(user.id, mono_transaction_id=f"m{i}",
                         created_at=datetime(2026, 10, 1 + i, tzinfo=timezone.utc)))
        assert repo.get_by_mono_transaction_id("m1").mono_transaction_id == "m1"
        page = repo.get_by_user_page(user.id, offset=0, limit=2)
        assert [t.mono_transaction_id for t in page] == ["m2", "m1"] and repo.count_by_user(user.id) == 3

    def test_page_filters_by_transaction_date(self, session, user):
        repo = SQLAlchemyTransactionRepository(session)
        for day in (30, 5, 12):
            repo.add(_tx(user.id, transaction_date=date(2026, 10, day) if day != 30 else date(2026, 9, 30)))
        october = dict(start=date(2026, 10, 1), end=date(2026, 10, 31))
        page = repo.get_by_user_page(user.id, offset=0, limit=10, **october)
        assert [t.transaction_date.day for t in page] == [12, 5]
        assert repo.count_by_user(user.id, **october) == 2
        assert repo.count_by_user(user.id) == 3

    def test_page_filters_by_category(self, session, user):
        repo = SQLAlchemyTransactionRepository(session)
        repo.add(_tx(user.id, category=BudgetCategory.NEEDS))
        repo.add(_tx(user.id, category=BudgetCategory.WANTS))
        repo.add(_tx(user.id, category=BudgetCategory.WANTS))
        wants = repo.get_by_user_page(user.id, offset=0, limit=10, category=BudgetCategory.WANTS)
        assert len(wants) == 2 and {t.category for t in wants} == {BudgetCategory.WANTS}
        assert repo.count_by_user(user.id, category=BudgetCategory.WANTS) == 2
        assert repo.count_by_user(user.id, category=BudgetCategory.SAVINGS) == 0


class TestBudgetRepository:
    def test_current_budget(self, session, user):
        repo = SQLAlchemyBudgetRepository(session)
        today = date.today()
        repo.add(Budget(user_id=user.id, monthly_income=Decimal("1000"), needs_allocated=Decimal("500"),
                        wants_allocated=Decimal("300"), savings_allocated=Decimal("200"),
                        period_start_date=today.replace(day=1), period_end_date=date(today.year + 1, 1, 1)))
        current = repo.get_current(user.id)
        assert isinstance(current, Budget) and current.monthly_income == Decimal("1000")
        current.reallocate(Decimal("2000"), Decimal("1000"), Decimal("600"), Decimal("400"))
        repo.update(current)
        session.expire_all()
        assert repo.get_by_id(current.id, user.id).monthly_income == Decimal("2000")
        assert repo.get_by_id(current.id, user.id + 1) is None


class TestPlanRepository:
    def test_obligations_and_goals(self, session, user):
        repo = SQLAlchemyPlanRepository(session)
        rent = repo.add_obligation(Obligation(user_id=user.id, name="Rent", amount=Decimal("8000")))
        goal = repo.add_goal(Goal(user_id=user.id, name="Vacation", target_amount=Decimal("10000")))
        assert [o.name for o in repo.list_obligations(user.id)] == ["Rent"]

        goal.contribute(Decimal("1500"))
        repo.update_goal(goal)
        session.expire_all()
        assert repo.get_goal(goal.id, user.id).saved_amount == Decimal("1500")

        assert repo.delete_obligation(rent.id, user.id) and not repo.delete_obligation(rent.id, user.id)
        assert repo.delete_goal(goal.id, user.id) and repo.list_goals(user.id) == []


class TestDeviceTokenRepository:
    def test_token_moves_to_the_latest_user_and_language_follows(self, session, user):
        other = SQLAlchemyUserRepository(session).add(User(email="o@b.c", password_hash=HASH))
        repo = SQLAlchemyDeviceTokenRepository(session)
        repo.upsert(user.id, "tok", "uk")
        saved = repo.upsert(other.id, "tok", "en")
        assert saved.user_id == other.id and repo.list_tokens(user.id) == []
        assert repo.language_for(other.id) == "en" and repo.language_for(user.id) is None
        assert repo.delete("tok", user.id) is False and repo.delete("tok", other.id) is True


class TestIdempotency:
    def test_lookup_by_key_is_per_user_and_duplicate_is_rejected(self, session, user):
        import pytest
        from app.domain.errors import DuplicateError
        repo = SQLAlchemyTransactionRepository(session)
        repo.add(_tx(user.id, idempotency_key="key-12345678"))
        assert repo.get_by_idempotency_key(user.id, "key-12345678") is not None
        assert repo.get_by_idempotency_key(user.id + 1, "key-12345678") is None
        with pytest.raises(DuplicateError):
            repo.add(_tx(user.id, idempotency_key="key-12345678"))


class TestRefreshTokenRepository:
    """Revocation is a single conditional UPDATE: only one refresh wins."""

    def test_a_token_is_revoked_only_once(self, session, user):
        from datetime import timedelta
        from app.domain.entities import RefreshToken
        from app.infrastructure.repositories.sqlalchemy_refresh_token_repo import SQLAlchemyRefreshTokenRepository
        repo = SQLAlchemyRefreshTokenRepository(session)
        now = datetime.now(timezone.utc)
        repo.add(RefreshToken(jti="j1", user_id=user.id, expires_at=now + timedelta(days=30)))
        session.commit()
        assert repo.revoke("j1", now, replaced_by="j2") is True
        assert repo.revoke("j1", now, replaced_by="j3") is False
        session.commit()
        session.expire_all()
        assert repo.get("j1").replaced_by == "j2"

    def test_a_superseded_token_points_at_itself_and_is_read_fresh_under_a_lock(self, session, user):
        """supersede() and get_for_update() read committed state."""
        from datetime import timedelta
        from sqlalchemy import update
        from app.domain.entities import RefreshToken
        from app.infrastructure.persistence.refresh_token_model import RefreshTokenModel
        from app.infrastructure.repositories.sqlalchemy_refresh_token_repo import SQLAlchemyRefreshTokenRepository
        repo = SQLAlchemyRefreshTokenRepository(session)
        now = datetime.now(timezone.utc)
        repo.add(RefreshToken(jti="s1", user_id=user.id, expires_at=now + timedelta(days=30)))
        session.commit()
        assert repo.get("s1").is_revoked is False                     # loaded into the identity map
        session.execute(update(RefreshTokenModel).where(RefreshTokenModel.jti == "s1")
                        .values(revoked_at=now, replaced_by="s2").execution_options(synchronize_session=False))
        fresh = repo.get_for_update("s1")
        assert fresh.is_rotated and fresh.replaced_by == "s2"
        session.commit()
        repo.add(RefreshToken(jti="s3", user_id=user.id, expires_at=now + timedelta(days=30)))
        session.commit()
        assert repo.supersede("s3", now) is True
        assert repo.supersede("s3", now) is False
        session.commit()
        token = repo.get_for_update("s3")
        assert token.is_superseded and not token.is_rotated and token.replaced_by == "s3"
        session.commit()
