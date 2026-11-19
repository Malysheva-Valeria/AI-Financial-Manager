"""Session tokens: issue, verify, rotate and revoke.
Refresh tokens rotate with reuse detection and a short retry window."""
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Callable, Optional

from app.domain.entities import RefreshToken, User
from app.domain.errors import InvalidTokenError
from app.domain.interfaces.repositories import IRefreshTokenRepository, IUserRepository
from app.domain.interfaces.token_service import ITokenService, TokenClaims
from app.domain.interfaces.unit_of_work import IUnitOfWork


@dataclass(frozen=True)
class TokenPair:
    access_token: str
    refresh_token: str


def _utc_now() -> datetime:
    return datetime.now(timezone.utc)


def _utc(moment: datetime) -> datetime:
    return moment if moment.tzinfo else moment.replace(tzinfo=timezone.utc)


class _LostRace(Exception):
    """Two requests rotated one token at the same moment and this one lost the conditional UPDATE."""


# How long a just-rotated refresh token may be presented again (its answer may have been lost on the way).
ROTATION_GRACE_SECONDS = 60


class SessionTokens:
    def __init__(
        self,
        user_repo: IUserRepository,
        refresh_repo: IRefreshTokenRepository,
        tokens: ITokenService,
        uow: IUnitOfWork,
        clock: Optional[Callable[[], datetime]] = None,
    ):
        self.user_repo = user_repo
        self.refresh_repo = refresh_repo
        self.tokens = tokens
        self.uow = uow
        self._now = clock or _utc_now   # injectable, so the grace window is tested without sleeping

    # ----------------------------------------------------------------- checks

    def _owner(self, claims: TokenClaims) -> User:
        user = self.user_repo.get_by_id(claims.user_id)
        if user is None:
            raise InvalidTokenError("user no longer exists")
        if claims.version != user.token_version:
            raise InvalidTokenError("token was revoked")
        # `iat` has whole seconds: compare with the creation second, not the exact microsecond.
        if int(claims.issued_at.timestamp()) < int(_utc(user.created_at).timestamp()):
            raise InvalidTokenError("token predates this account")
        return user

    def authenticate(self, access_token: str) -> User:
        """The user an access token belongs to. Raises InvalidTokenError."""
        return self._owner(self.tokens.decode_access_token(access_token))

    # ------------------------------------------------------------------ issue

    def _issue(self, user: User) -> tuple[TokenPair, str]:
        now = self._now()
        refresh = self.tokens.create_refresh_token(user.id, user.token_version)
        self.refresh_repo.delete_expired(user.id, now)
        self.refresh_repo.add(RefreshToken(jti=refresh.jti, user_id=user.id, expires_at=refresh.expires_at))
        return TokenPair(self.tokens.create_access_token(user.id, user.token_version), refresh.token), refresh.jti

    def issue(self, user: User) -> TokenPair:
        """A new session (register / sign in)."""
        with self.uow.transaction():
            return self._issue(user)[0]

    # ---------------------------------------------------------------- refresh

    def refresh(self, refresh_token: str) -> TokenPair:
        """Exchange a refresh token for a new pair; the presented token stops working. Raises InvalidTokenError.
        The rules are in the table at the top of this module."""
        claims = self.tokens.decode_refresh_token(refresh_token)
        user = self._owner(claims)
        record = self.refresh_repo.get(claims.jti or "")
        if record is None or record.user_id != user.id:
            raise InvalidTokenError("unknown refresh token")
        if not record.is_revoked:
            try:
                with self.uow.transaction():
                    pair, new_jti = self._issue(user)
                    if not self.refresh_repo.revoke(record.jti, self._now(), replaced_by=new_jti):
                        raise _LostRace()   # a concurrent request rotated it first: roll back, decide again below
                    return pair
            except _LostRace:
                pass
        return self._decide_revoked(user, record.jti)

    def _decide_revoked(self, user: User, jti: str) -> TokenPair:
        """A revoked token came back: a retry within the window, a late retry, a sign-out or reuse (the table above)."""
        with self.uow.transaction():
            outcome = self._decide_locked(user, jti)
        if isinstance(outcome, TokenPair):
            return outcome
        raise InvalidTokenError(outcome)   # after the commit: superseding a successor / ending sessions must stay

    def _decide_locked(self, user: User, jti: str) -> TokenPair | str:
        """Rotate inside a transaction; returns a pair or the reason for a 401."""
        record = self.refresh_repo.get_for_update(jti)   # waits for a concurrent refresh of the same token
        if record is None:
            raise InvalidTokenError("unknown refresh token")
        now = self._now()
        if not record.is_revoked:   # only on databases without row locks, after a lost race: plain rotation
            pair, new_jti = self._issue(user)
            if not self.refresh_repo.revoke(record.jti, now, replaced_by=new_jti):
                raise InvalidTokenError("refresh in progress")
            return pair
        if record.replaced_by is None:
            return "refresh token was revoked"   # signed out on that device: just refuse it
        if record.is_rotated:
            successor = self.refresh_repo.get_for_update(record.replaced_by)
            if successor is not None and not successor.is_revoked:
                if record.rotated_within(ROTATION_GRACE_SECONDS, now=now):
                    # Lost rotation response: issue a new pair and supersede the unused successor.
                    pair, new_jti = self._issue(user)
                    if not self.refresh_repo.supersede(successor.jti, now):
                        raise InvalidTokenError("refresh in progress")   # not reachable under the row lock
                    self.refresh_repo.set_replaced_by(record.jti, new_jti)
                    return pair
                # Too late to tell a lost answer from a thief who exchanged the copy first: end the family.
                self.refresh_repo.supersede(successor.jti, now)
                return "refresh token was already rotated"
            if successor is not None and successor.is_superseded:
                return "refresh token was already rotated"   # the family has no live token left
        # Token reuse: end every session.
        self._revoke_every_session(user)
        return "refresh token was already used"

    def _revoke_every_session(self, user: User) -> None:
        self.refresh_repo.revoke_all(user.id, self._now())
        user.token_version += 1
        self.user_repo.update(user)

    def _end_all_sessions(self, user: User) -> None:
        with self.uow.transaction():
            self._revoke_every_session(user)

    # ----------------------------------------------------------------- logout

    def revoke(self, refresh_token: str) -> None:
        """Sign out this device. An invalid or already revoked token is not an error (logout is idempotent).
        A rotated token takes its unused successor with it; a superseded one is reuse (the table above)."""
        try:
            claims = self.tokens.decode_refresh_token(refresh_token)
        except InvalidTokenError:
            return
        user = self.user_repo.get_by_id(claims.user_id)
        if user is None or claims.version != user.token_version:
            return   # its sessions were already ended
        with self.uow.transaction():
            record = self.refresh_repo.get_for_update(claims.jti or "")
            if record is None or record.user_id != user.id:
                return
            now = self._now()
            if not record.is_revoked:
                self.refresh_repo.revoke(record.jti, now)
            elif record.is_superseded:
                self._revoke_every_session(user)
            elif record.is_rotated:
                successor = self.refresh_repo.get_for_update(record.replaced_by or "")
                if successor is not None and not successor.is_revoked:
                    self.refresh_repo.supersede(successor.jti, now)

    def end_all_sessions(self, user: User) -> None:
        """Sign out everywhere: every refresh token is revoked and every access token stops working."""
        self._end_all_sessions(user)
