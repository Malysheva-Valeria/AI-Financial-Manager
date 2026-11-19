"""Unit of Work: repositories stage changes, `with uow.transaction()` commits them.
Nested scopes commit only at the outermost level."""
import abc
import logging
from contextlib import contextmanager
from typing import Callable, Iterator

logger = logging.getLogger(__name__)


class IUnitOfWork(abc.ABC):
    def __init__(self) -> None:
        self._depth = 0
        self._after_commit: list[Callable[[], None]] = []

    @abc.abstractmethod
    def commit(self) -> None:
        raise NotImplementedError

    @abc.abstractmethod
    def rollback(self) -> None:
        raise NotImplementedError

    @contextmanager
    def transaction(self) -> Iterator["IUnitOfWork"]:
        self._depth += 1
        try:
            yield self
        except BaseException:
            self._depth -= 1
            if self._depth == 0:
                self._after_commit.clear()
                self.rollback()
            raise
        self._depth -= 1
        if self._depth == 0:
            try:
                self.commit()
            except BaseException:
                self._after_commit.clear()
                self.rollback()
                raise
            callbacks, self._after_commit = self._after_commit, []
            for callback in callbacks:
                try:
                    callback()
                except Exception:  # a failed side effect (e.g. a push) must not undo or hide the commit
                    logger.exception("after-commit callback failed")

    def release(self) -> None:
        """Return the DB connection to the pool before a slow external call.
        No-op inside a transaction."""
        if self._depth == 0:
            self._release()

    def _release(self) -> None:
        """Adapter hook for release(); nothing to do for a unit of work without connections."""

    def after_commit(self, callback: Callable[[], None]) -> None:
        """Run `callback` once the outermost transaction has committed (immediately if none is open).
        Use it for side effects that must not happen for work that gets rolled back, e.g. push notifications."""
        if self._depth == 0:
            callback()
        else:
            self._after_commit.append(callback)
