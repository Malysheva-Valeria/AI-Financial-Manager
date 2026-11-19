"""Session lifecycle: rotation, reuse detection, logout, deleted accounts."""
import time
from datetime import datetime, timedelta, timezone

import pytest
from fastapi import Depends
from fastapi.testclient import TestClient
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine, select

from app.core.database import get_session
from app.infrastructure.persistence.refresh_token_model import RefreshTokenModel
from app.infrastructure.persistence.user_model import UserModel
from app.main import app
from app.application.use_cases.auth.session_tokens import SessionTokens
from app.infrastructure.rate_limit.memory_limiter import SlidingWindowLimiter
from app.presentation.api.dependencies import (
    get_login_limiter, get_refresh_token_repository, get_session_tokens, get_token_service, get_unit_of_work, get_user_repository,
)

client = TestClient(app)
PASSWORD = "Str0ng-Password1"


@pytest.fixture
def db():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    SQLModel.metadata.create_all(engine)
    with Session(engine) as session:
        app.dependency_overrides[get_session] = lambda: session
        limiter = SlidingWindowLimiter()   # a fresh per-account sign-in counter: the tests sign in a lot
        app.dependency_overrides[get_login_limiter] = lambda: limiter
        yield session
    app.dependency_overrides = {}


def register(email="owner@example.com") -> dict:
    r = client.post("/api/v1/auth/register", json={"email": email, "password": PASSWORD})
    assert r.status_code == 201, r.text
    return r.json()


def refresh(token: str):
    return client.post("/api/v1/auth/refresh", json={"refresh_token": token})


def me(access: str):
    return client.get("/api/v1/users/me", headers={"Authorization": f"Bearer {access}"})


def test_refresh_rotates_and_a_used_token_stops_working(db):
    first = register()
    second = refresh(first["refresh_token"])
    assert second.status_code == 200
    assert second.json()["refresh_token"] != first["refresh_token"]
    assert me(second.json()["access_token"]).status_code == 200
    third = refresh(second.json()["refresh_token"])            # successor was used
    assert third.status_code == 200
    # the first token is refused
    assert refresh(first["refresh_token"]).status_code == 401


def test_reusing_a_rotated_token_ends_every_session_of_the_account(db):
    stolen = register()
    legit = refresh(stolen["refresh_token"]).json()
    newer = refresh(legit["refresh_token"]).json()
    assert refresh(stolen["refresh_token"]).status_code == 401      # the copy shows up again...
    assert refresh(newer["refresh_token"]).status_code == 401       # ...so the current session is ended too
    assert me(newer["access_token"]).status_code == 401             # including its access token
    assert db.exec(select(UserModel)).one().token_version == 1


def test_a_retry_after_a_lost_refresh_answer_does_not_sign_out_other_devices(db):
    """Retry after a lost rotation response."""
    phone = register()
    tablet = client.post("/api/v1/auth/login", json={"email": "owner@example.com", "password": PASSWORD}).json()
    lost = refresh(phone["refresh_token"])
    assert lost.status_code == 200                                  # ...but the phone never saw this answer
    retry = refresh(phone["refresh_token"])
    assert retry.status_code == 200
    assert me(retry.json()["access_token"]).status_code == 200
    assert refresh(retry.json()["refresh_token"]).status_code == 200
    assert me(tablet["access_token"]).status_code == 200            # the other device is untouched
    assert refresh(tablet["refresh_token"]).status_code == 200
    assert refresh(lost.json()["refresh_token"]).status_code == 401  # the lost pair was replaced


class Clock:
    """The time SessionTokens sees: the grace window is tested by moving it, not by sleeping."""

    def __init__(self):
        self.now = datetime.now(timezone.utc)

    def __call__(self) -> datetime:
        return self.now

    def advance(self, seconds: float) -> None:
        self.now += timedelta(seconds=seconds)


@pytest.fixture
def clock(db):
    clock = Clock()

    def sessions_at_test_time(
        users=Depends(get_user_repository), refresh_tokens=Depends(get_refresh_token_repository),
        tokens=Depends(get_token_service), uow=Depends(get_unit_of_work),
    ) -> SessionTokens:
        return SessionTokens(users, refresh_tokens, tokens, uow, clock=clock)

    app.dependency_overrides[get_session_tokens] = sessions_at_test_time
    return clock


def two_devices() -> tuple[dict, dict]:
    phone = register()
    tablet = client.post("/api/v1/auth/login", json={"email": "owner@example.com", "password": PASSWORD}).json()
    return phone, tablet


def token_version(db) -> int:
    db.expire_all()
    return db.exec(select(UserModel)).one().token_version


@pytest.mark.parametrize("seconds, status", [(59, 200), (61, 401)])
def test_the_grace_window_lasts_sixty_seconds(db, clock, seconds, status):
    """Retry window is 60 s; after it only this device is signed out."""
    phone, tablet = two_devices()
    assert refresh(phone["refresh_token"]).status_code == 200     # the answer is lost
    clock.advance(seconds)
    assert refresh(phone["refresh_token"]).status_code == status
    assert token_version(db) == 0
    assert me(tablet["access_token"]).status_code == 200


# Refresh token rotation rules

def test_regular_rotation_goes_on_and_on(db, clock):
    """Regular rotation keeps the session alive."""
    current = register()
    for _ in range(3):
        clock.advance(30 * 60)
        r = refresh(current["refresh_token"])
        assert r.status_code == 200
        assert me(r.json()["access_token"]).status_code == 200
        current = r.json()
    assert token_version(db) == 0


def test_a_retry_within_the_window_gets_a_pair_and_leaves_other_devices_alone(db, clock):
    """Lost response, retry within 60 s while R1 is unused."""
    phone, tablet = two_devices()
    assert refresh(phone["refresh_token"]).status_code == 200      # lost
    clock.advance(45)
    retry = refresh(phone["refresh_token"])
    assert retry.status_code == 200
    assert me(retry.json()["access_token"]).status_code == 200
    clock.advance(30 * 60)
    assert refresh(retry.json()["refresh_token"]).status_code == 200
    assert me(tablet["access_token"]).status_code == 200
    assert refresh(tablet["refresh_token"]).status_code == 200
    assert token_version(db) == 0


def test_theft_the_attacker_rotates_first_and_the_victim_comes_back_late(db, clock):
    """Attacker rotates a copied token first; the victim's late retry ends every session."""
    victim = register()
    r1 = refresh(victim["refresh_token"]).json()
    clock.advance(30 * 60)
    attacker = refresh(r1["refresh_token"]).json()
    clock.advance(10 * 60)
    assert refresh(victim["refresh_token"]).status_code == 401
    assert token_version(db) == 1
    assert me(attacker["access_token"]).status_code == 401
    assert refresh(attacker["refresh_token"]).status_code == 401


def test_a_waiting_attacker_loses_the_chain_and_is_caught_on_the_next_refresh(db, clock):
    """Idle attacker: the victim's late retry supersedes the attacker's token."""
    t0, tablet = two_devices()
    t1 = refresh(t0["refresh_token"]).json()                       # the victim's normal rotation
    clock.advance(30 * 60)
    attacker = refresh(t1["refresh_token"]).json()                 # the copy of T1, exchanged first
    clock.advance(5 * 60)
    assert refresh(t1["refresh_token"]).status_code == 401         # the victim, late
    assert token_version(db) == 0
    assert me(tablet["access_token"]).status_code == 200           # nobody else is signed out yet
    clock.advance(20 * 60)
    assert refresh(attacker["refresh_token"]).status_code == 401   # no live chain for the attacker
    assert token_version(db) == 1
    assert me(attacker["access_token"]).status_code == 401


def test_theft_the_victim_retries_within_the_window_after_the_attacker(db, clock):
    """(c) within the window: the victim's retry supersedes the attacker's token; the attacker's next refresh is
    reuse and ends every session (the attacker's included)."""
    victim = register()
    attacker = refresh(victim["refresh_token"]).json()
    clock.advance(20)
    assert refresh(victim["refresh_token"]).status_code == 200
    clock.advance(30 * 60)
    assert refresh(attacker["refresh_token"]).status_code == 401
    assert token_version(db) == 1
    assert me(attacker["access_token"]).status_code == 401


def test_a_replay_within_the_window_cannot_silently_take_the_session(db, clock):
    """Replay within the window: the victim's next refresh detects reuse."""
    victim = register()
    stolen = victim["refresh_token"]
    b = refresh(stolen).json()
    clock.advance(10)
    attacker = refresh(stolen)
    assert attacker.status_code == 200                             # the reuse-interval compromise
    clock.advance(30 * 60)
    assert refresh(b["refresh_token"]).status_code == 401          # B was superseded
    assert token_version(db) == 1
    assert me(attacker.json()["access_token"]).status_code == 401
    assert refresh(attacker.json()["refresh_token"]).status_code == 401
    clock.advance(25 * 24 * 3600)
    assert refresh(attacker.json()["refresh_token"]).status_code == 401


def test_the_victim_refreshing_first_makes_the_replay_reuse(db, clock):
    """Victim already used B when the copy of R0 is replayed."""
    victim = register()
    b = refresh(victim["refresh_token"]).json()
    c = refresh(b["refresh_token"]).json()
    clock.advance(5)
    assert refresh(victim["refresh_token"]).status_code == 401
    assert token_version(db) == 1
    assert me(c["access_token"]).status_code == 401


def test_a_late_retry_ends_the_family_but_not_the_other_devices(db, clock):
    """Late retry with an unused successor: only this device is signed out."""
    phone, tablet = two_devices()
    lost = refresh(phone["refresh_token"]).json()
    clock.advance(5 * 60)
    assert refresh(phone["refresh_token"]).status_code == 401
    assert refresh(phone["refresh_token"]).status_code == 401      # again: still only this device
    assert token_version(db) == 0
    assert me(tablet["access_token"]).status_code == 200
    assert refresh(tablet["refresh_token"]).status_code == 200
    live = db.exec(select(RefreshTokenModel).where(RefreshTokenModel.revoked_at.is_(None))).all()
    assert len(live) == 1                                          # the tablet's; the phone's family is dead
    assert refresh(lost["refresh_token"]).status_code == 401       # whoever holds the lost successor: reuse
    assert token_version(db) == 1


def test_an_old_stolen_token_replayed_late_gets_nothing_and_trips_the_wire(db, clock):
    """Late replay of an old copy is refused and supersedes the live successor."""
    t0 = register()
    t1 = refresh(t0["refresh_token"]).json()
    clock.advance(120)
    assert [refresh(t0["refresh_token"]).status_code for _ in range(5)] == [401] * 5
    assert token_version(db) == 0
    assert db.exec(select(RefreshTokenModel).where(RefreshTokenModel.revoked_at.is_(None))).all() == []
    assert refresh(t1["refresh_token"]).status_code == 401
    assert token_version(db) == 1
    assert me(t1["access_token"]).status_code == 401


def test_a_late_retry_after_the_successor_was_used_is_still_reuse(db, clock):
    """Reuse is detected once the successor was used."""
    stolen, tablet = two_devices()
    legit = refresh(stolen["refresh_token"]).json()
    assert refresh(legit["refresh_token"]).status_code == 200     # successor was used
    clock.advance(5 * 60)
    assert refresh(stolen["refresh_token"]).status_code == 401
    assert me(tablet["access_token"]).status_code == 401          # every session ended
    assert token_version(db) == 1


def test_the_lost_successor_is_a_tripwire_after_a_retry(db, clock):
    """A superseded token is never valid again."""
    a = register()
    b = refresh(a["refresh_token"]).json()                        # lost
    c = refresh(a["refresh_token"]).json()                        # the retry
    clock.advance(1)
    assert refresh(b["refresh_token"]).status_code == 401
    assert token_version(db) == 1
    assert refresh(c["refresh_token"]).status_code == 401
    assert me(c["access_token"]).status_code == 401


def test_w1_a_second_retry_within_the_window_still_gets_a_pair(db, clock):
    """A second lost response is still treated as a retry."""
    phone, tablet = two_devices()
    assert refresh(phone["refresh_token"]).status_code == 200      # A -> B, lost
    clock.advance(10)
    assert refresh(phone["refresh_token"]).status_code == 200      # A -> C, lost again
    clock.advance(10)
    third = refresh(phone["refresh_token"])                        # A -> D
    assert third.status_code == 200
    assert refresh(third.json()["refresh_token"]).status_code == 200
    assert me(tablet["access_token"]).status_code == 200
    assert token_version(db) == 0


def test_presenting_a_token_after_its_successor_signed_out_is_reuse(db, clock):
    """Old token after sign-out is reuse."""
    phone, tablet = two_devices()
    r1 = refresh(phone["refresh_token"]).json()
    assert client.post("/api/v1/auth/logout", json={"refresh_token": r1["refresh_token"]}).status_code == 204
    clock.advance(5)
    assert refresh(phone["refresh_token"]).status_code == 401
    assert token_version(db) == 1


def test_the_attacker_rotating_on_after_the_replay_is_still_caught(db, clock):
    """Thief keeps rotating; the victim's refresh still ends every session."""
    victim = register()
    b = refresh(victim["refresh_token"]).json()
    clock.advance(30)
    thief = refresh(victim["refresh_token"]).json()
    for _ in range(3):
        clock.advance(30 * 60)
        thief = refresh(thief["refresh_token"]).json()
    assert refresh(b["refresh_token"]).status_code == 401
    assert token_version(db) == 1
    assert me(thief["access_token"]).status_code == 401
    assert refresh(thief["refresh_token"]).status_code == 401


def logout(token: str):
    return client.post("/api/v1/auth/logout", json={"refresh_token": token})


def test_signing_out_with_a_superseded_token_ends_every_session(db, clock):
    """(d): the victim holds B, superseded by a thief's replay within the window, and signs out instead of
    refreshing. Logout answers 204 as always, and the thief's chain does not survive it."""
    victim = register()
    b = refresh(victim["refresh_token"]).json()
    clock.advance(10)
    thief = refresh(victim["refresh_token"]).json()
    assert logout(b["refresh_token"]).status_code == 204
    assert token_version(db) == 1
    assert refresh(thief["refresh_token"]).status_code == 401
    assert me(thief["access_token"]).status_code == 401
    assert logout(b["refresh_token"]).status_code == 204           # again: nothing more happens
    assert token_version(db) == 1


def test_signing_out_after_a_lost_refresh_answer_leaves_no_live_token(db, clock):
    """Logout after a lost refresh response also revokes the unseen pair."""
    phone, tablet = two_devices()
    lost = refresh(phone["refresh_token"]).json()
    assert logout(phone["refresh_token"]).status_code == 204
    assert token_version(db) == 0
    assert me(tablet["access_token"]).status_code == 200
    live = db.exec(select(RefreshTokenModel).where(RefreshTokenModel.revoked_at.is_(None))).all()
    assert len(live) == 1
    assert refresh(lost["refresh_token"]).status_code == 401


def test_a_token_can_be_revoked_only_once(db):
    """Conditional UPDATE prevents forked sessions on concurrent refreshes."""
    from app.infrastructure.repositories.sqlalchemy_refresh_token_repo import SQLAlchemyRefreshTokenRepository
    register()
    jti = db.exec(select(RefreshTokenModel)).one().jti
    repo = SQLAlchemyRefreshTokenRepository(db)
    now = datetime.now(timezone.utc)
    assert repo.revoke(jti, now, replaced_by="next") is True
    assert repo.revoke(jti, now, replaced_by="other") is False
    db.expire_all()
    assert db.get(RefreshTokenModel, jti).replaced_by == "next"


def test_logout_revokes_the_refresh_token_on_the_server(db):
    tokens = register()
    r = client.post("/api/v1/auth/logout", json={"refresh_token": tokens["refresh_token"]})
    assert r.status_code == 204
    assert refresh(tokens["refresh_token"]).status_code == 401
    # repeating it, or sending garbage, is harmless
    assert client.post("/api/v1/auth/logout", json={"refresh_token": tokens["refresh_token"]}).status_code == 204
    assert client.post("/api/v1/auth/logout", json={"refresh_token": "not.a.jwt"}).status_code == 204


def test_logout_of_one_device_keeps_the_other(db):
    phone = register()
    tablet = client.post("/api/v1/auth/login", json={"email": "owner@example.com", "password": PASSWORD}).json()
    client.post("/api/v1/auth/logout", json={"refresh_token": phone["refresh_token"]})
    assert refresh(phone["refresh_token"]).status_code == 401       # the signed-out token is refused...
    assert me(tablet["access_token"]).status_code == 200            # ...without ending the other device's session
    assert refresh(tablet["refresh_token"]).status_code == 200


def test_an_access_token_is_not_a_refresh_token(db):
    tokens = register()
    assert refresh(tokens["access_token"]).status_code == 401
    assert refresh("not.a.jwt").status_code == 401


def test_tokens_of_a_deleted_account_do_not_open_a_new_account_with_the_same_email(db):
    old = register("victim@example.com")
    assert client.delete("/api/v1/users/me", headers={"Authorization": f"Bearer {old['access_token']}"}).status_code == 204
    assert db.exec(select(RefreshTokenModel)).all() == []
    time.sleep(1.05)   # tokens carry whole seconds; a new account is never older than the second of a token
    register("victim@example.com")
    assert me(old["access_token"]).status_code == 401
    assert refresh(old["refresh_token"]).status_code == 401


def test_expired_refresh_records_are_cleaned_up_on_the_next_sign_in(db):
    from datetime import datetime, timedelta, timezone
    register()
    row = db.exec(select(RefreshTokenModel)).one()
    row.expires_at = datetime.now(timezone.utc) - timedelta(days=1)
    db.add(row)
    db.commit()
    client.post("/api/v1/auth/login", json={"email": "owner@example.com", "password": PASSWORD})
    rows = db.exec(select(RefreshTokenModel)).all()
    assert len(rows) == 1 and rows[0].jti != row.jti


def _race_on_postgres(trials: int, late: bool) -> None:
    """Concurrent refreshes of one token on PostgreSQL."""
    import threading

    from postgres_support import pg_test_url, reset_schema

    url = pg_test_url()
    if not url:
        pytest.skip("TEST_DATABASE_URL not set")
    engine = create_engine(url, pool_size=8)
    reset_schema(engine)
    SQLModel.metadata.create_all(engine)
    clock = Clock()

    def per_request_session():
        with Session(engine) as session:
            yield session

    def sessions_at_test_time(
        users=Depends(get_user_repository), refresh_tokens=Depends(get_refresh_token_repository),
        tokens=Depends(get_token_service), uow=Depends(get_unit_of_work),
    ) -> SessionTokens:
        return SessionTokens(users, refresh_tokens, tokens, uow, clock=clock)

    app.dependency_overrides[get_session] = per_request_session
    app.dependency_overrides[get_session_tokens] = sessions_at_test_time
    try:
        for trial in range(trials):
            email = f"race{trial}@example.com"
            tokens = register(email)
            if late:
                assert refresh(tokens["refresh_token"]).status_code == 200   # the answer is lost
                clock.advance(5 * 60)
            barrier = threading.Barrier(4)
            statuses: list[int] = []

            def present():
                barrier.wait()
                statuses.append(refresh(tokens["refresh_token"]).status_code)

            threads = [threading.Thread(target=present) for _ in range(4)]
            for t in threads:
                t.start()
            for t in threads:
                t.join()
            with Session(engine) as s:
                user = s.exec(select(UserModel).where(UserModel.email == email)).one()
                live = s.exec(select(RefreshTokenModel).where(RefreshTokenModel.user_id == user.id)
                              .where(RefreshTokenModel.revoked_at.is_(None))).all()
            assert statuses == ([401] * 4 if late else [200] * 4), (trial, statuses)
            assert len(live) == (0 if late else 1), (trial, statuses)
            assert user.token_version == 0, (trial, statuses)
    finally:
        app.dependency_overrides = {}
        engine.dispose()


def test_concurrent_refreshes_with_one_token_never_fork_the_session_on_postgres():
    """10 x 4 concurrent retries: every request gets a pair and one token stays live."""
    _race_on_postgres(10, late=False)


def test_concurrent_late_retries_end_only_the_family_on_postgres():
    """(e) + (f): four late retries at once all get 401 and no session ends (the first supersedes the successor,
    the others see the dead family), whatever the interleaving."""
    _race_on_postgres(5, late=True)
