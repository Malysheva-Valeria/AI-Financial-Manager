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
