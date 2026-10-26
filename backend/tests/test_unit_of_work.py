"""A business operation is atomic: all of it is committed, or none of it. Data is read back from a second,
independent session, so only what was really committed is visible."""
from datetime import date, timedelta
from decimal import Decimal

import pytest
from fakes import FakeAI, NullUnitOfWork
from plan_support import make_plan_stack
from sqlmodel import Session, SQLModel, create_engine, select

from app.application.services.plan_service import PlanService
from app.domain.entities import Obligation
from app.infrastructure.persistence.budget_model import BudgetModel
from app.infrastructure.persistence.device_token_model import DeviceTokenModel
from app.infrastructure.persistence.plan_model import GoalModel, ObligationModel
from app.infrastructure.persistence.unit_of_work import SQLAlchemyUnitOfWork
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.repositories.sqlalchemy_budget_repo import SQLAlchemyBudgetRepository
from app.infrastructure.repositories.sqlalchemy_plan_repo import SQLAlchemyPlanRepository
from app.infrastructure.repositories.sqlalchemy_transaction_repo import SQLAlchemyTransactionRepository


class TestUnitOfWorkSemantics:
    def test_commits_once_when_scopes_nest(self):
        uow = NullUnitOfWork()
        with uow.transaction():
            with uow.transaction():
                pass
            assert uow.commits == 0          # the inner scope does not commit
        assert (uow.commits, uow.rollbacks) == (1, 0)

    def test_an_exception_rolls_everything_back(self):
        uow = NullUnitOfWork()
        with pytest.raises(RuntimeError):
            with uow.transaction():
                with uow.transaction():
                    raise RuntimeError("boom")
        assert (uow.commits, uow.rollbacks) == (0, 1)

    def test_after_commit_runs_only_after_a_successful_commit(self):
        uow, seen = NullUnitOfWork(), []
        with uow.transaction():
            uow.after_commit(lambda: seen.append(("pushed", uow.commits)))
            assert seen == []
        assert seen == [("pushed", 1)]       # it saw the committed state

    def test_after_commit_is_dropped_on_rollback_and_runs_at_once_outside_a_transaction(self):
        uow, seen = NullUnitOfWork(), []
        with pytest.raises(ValueError):
            with uow.transaction():
                uow.after_commit(lambda: seen.append("never"))
                raise ValueError
        uow.after_commit(lambda: seen.append("now"))
        assert seen == ["now"]

    def test_a_failing_callback_does_not_undo_the_commit(self):
        uow = NullUnitOfWork()
        with uow.transaction():
            uow.after_commit(lambda: 1 / 0)
        assert (uow.commits, uow.rollbacks) == (1, 0)

    def test_a_failing_commit_rolls_back_and_drops_callbacks(self):
        class BrokenCommit(NullUnitOfWork):
            def commit(self):
                raise RuntimeError("disk full")

        uow, seen = BrokenCommit(), []
        with pytest.raises(RuntimeError):
            with uow.transaction():
                uow.after_commit(lambda: seen.append("never"))
        assert uow.rollbacks == 1 and seen == []


@pytest.fixture
def engine(tmp_path):
    engine = create_engine(f"sqlite:///{tmp_path / 'uow.db'}", connect_args={"check_same_thread": False})
    SQLModel.metadata.create_all(engine)
    with Session(engine) as s:
        s.add(UserModel(id=1, email="a@b.c", password_hash="x" * 60, tracking_mode="MANUAL"))
        today = date.today()
        s.add(BudgetModel(user_id=1, monthly_income=Decimal("30000"), needs_allocated=Decimal("15000"),
                          wants_allocated=Decimal("9000"), savings_allocated=Decimal("6000"),
                          period_start_date=today.replace(day=1), period_end_date=today + timedelta(days=40)))
        s.commit()
    yield engine
    engine.dispose()


def stored(engine, model):
    """What a different connection sees: only committed rows."""
    with Session(engine) as other:
        return list(other.exec(select(model)).all())


def plan_service(session, ai=None, plan_repo=None):
    return make_plan_stack(session, ai or FakeAI(), plan_repo)


class TestCommitsReallyHappen:
    def test_a_repository_alone_stages_but_does_not_commit(self, engine):
        with Session(engine) as session:
            SQLAlchemyPlanRepository(session).add_obligation(Obligation(user_id=1, name="Rent", amount=8000))
            assert stored(engine, ObligationModel) == []
            session.rollback()
        assert stored(engine, ObligationModel) == []

    def test_a_service_call_commits(self, engine):
        with Session(engine) as session:
            plan_service(session).add_obligation(1, "Rent", 8000)
        assert [o.name for o in stored(engine, ObligationModel)] == ["Rent"]

    def test_stale_apns_token_cleanup_in_its_own_session_is_committed(self, engine, monkeypatch):
        from app.presentation.api import dependencies

        with Session(engine) as s:
            s.add(DeviceTokenModel(user_id=1, token="ab" * 32, language="uk"))
            s.commit()
        monkeypatch.setattr(dependencies, "engine", engine)

        assert dependencies._delete_token_in_new_session("ab" * 32) is True
        assert stored(engine, DeviceTokenModel) == []


class TestChatIsAtomic:
    def test_a_storage_failure_on_the_second_edit_undoes_the_first(self, engine):
        class FailsOnGoal(SQLAlchemyPlanRepository):
            def add_goal(self, goal):
                raise RuntimeError("database went away")

        ai = FakeAI(actions=[
            {"type": "add_obligation", "name": "Rent", "amount": 8000},
            {"type": "add_goal", "name": "Trip", "target_amount": 10000},
        ], reply="ok")
        with Session(engine) as session:
            service = plan_service(session, ai, plan_repo=FailsOnGoal(session))
            with pytest.raises(RuntimeError):
                service.chat(1, "rent 8000 and a goal trip for 10000")
        assert stored(engine, ObligationModel) == [] and stored(engine, GoalModel) == []

    def test_a_rejected_edit_does_not_stop_the_valid_ones(self, engine):
        ai = FakeAI(actions=[
            {"type": "add_obligation", "name": "Rent", "amount": 8000},
            {"type": "add_goal", "name": "Void", "target_amount": -5},      # breaks a rule: rejected
            {"type": "add_obligation", "name": "Internet", "amount": 300},
        ], reply="ok")
        with Session(engine) as session:
            out = plan_service(session, ai).chat(1, "додай платіж оренда 8000, ціль Trip 10000, відклав 500")
        assert [a["name"] for a in out["applied"]] == ["Rent", "Internet"]
        assert sorted(o.name for o in stored(engine, ObligationModel)) == ["Internet", "Rent"]
        assert stored(engine, GoalModel) == []

    def test_all_valid_edits_are_committed_together(self, engine):
        ai = FakeAI(actions=[
            {"type": "add_obligation", "name": "Rent", "amount": 8000},
            {"type": "add_goal", "name": "Trip", "target_amount": 10000},
            {"type": "contribute_goal", "name": "Trip", "amount": 500},
        ], reply="ok")
        with Session(engine) as session:
            plan_service(session, ai).chat(1, "додай платіж оренда 8000, ціль Trip 10000, відклав 500")
        assert [g.saved_amount for g in stored(engine, GoalModel)] == [Decimal("500.00")]
        assert len(stored(engine, ObligationModel)) == 1


def test_goal_push_is_sent_only_after_the_commit(engine):
    sent = []

    class Spy:
        def send_push_notification(self, user_id, title, body):
            with Session(engine) as other:    # at push time the contribution must already be visible
                saved = other.exec(select(GoalModel)).one().saved_amount
            sent.append(saved)

    with Session(engine) as session:
        service = PlanService(SQLAlchemyPlanRepository(session), SQLAlchemyBudgetRepository(session),
                              SQLAlchemyTransactionRepository(session), FakeAI(), Spy(), "en",
                              uow=SQLAlchemyUnitOfWork(session))
        goal = service.add_goal(1, "Trip", 1000, None)
        service.contribute(1, goal.id, 600)          # crosses 50%: a push is due
    assert sent == [Decimal("600.00")]
