from app.domain.interfaces.repositories import IUserRepository
from app.infrastructure.persistence.user_model import UserModel


class DeleteAccountUseCase:
    """
    Permanently deletes a user account.

    Transactions and budgets are removed automatically by the database via
    FK ondelete=CASCADE — no application-level cleanup needed.
    """

    def __init__(self, user_repo: IUserRepository):
        self.user_repo = user_repo

    def execute(self, user: UserModel) -> None:
        self.user_repo.delete(user.id)
