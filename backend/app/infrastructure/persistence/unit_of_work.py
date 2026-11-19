from sqlmodel import Session

from app.domain.interfaces.unit_of_work import IUnitOfWork


class SQLAlchemyUnitOfWork(IUnitOfWork):
    """One request's session; commit and rollback act on it."""

    def __init__(self, session: Session):
        super().__init__()
        self.session = session

    def commit(self) -> None:
        self.session.commit()

    def rollback(self) -> None:
        self.session.rollback()

    def _release(self) -> None:
        # Only reads can be pending here (writes go through transaction(), which has committed): ending the
        # transaction returns the connection to the pool. Entities are detached dataclasses, so nothing goes stale.
        self.session.rollback()
