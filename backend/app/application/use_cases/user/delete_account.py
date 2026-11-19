from app.domain.interfaces.repositories import IUserRepository
from app.domain.entities import User


class DeleteAccountUseCase:
    """Delete a user; related rows are removed by FK cascade."""

    def __init__(self, user_repo: IUserRepository):
        self.user_repo = user_repo

    def execute(self, user: User) -> None:
        self.user_repo.delete(user.id)
