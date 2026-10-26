import abc
from datetime import date
from typing import Optional

from app.domain.entities import Budget, DeviceToken, Goal, Obligation, Transaction, User
from app.domain.value_objects.budget_category import BudgetCategory


class IUserRepository(abc.ABC):
    """
    User Repository Interface.
    Follows Dependency Inversion Principle.
    """

    @abc.abstractmethod
    def get_by_email(self, email: str) -> Optional[User]:
        """Find user by email."""
        raise NotImplementedError

    @abc.abstractmethod
    def get_by_webhook_hash(self, webhook_hash: str) -> Optional[User]:
        """Find user by their unique webhook hash."""
        raise NotImplementedError

    @abc.abstractmethod
    def add(self, user: User) -> User:
        """Add new user to repository."""
        raise NotImplementedError

    @abc.abstractmethod
    def update(self, user: User) -> User:
        """Update existing user."""
        raise NotImplementedError

    @abc.abstractmethod
    def delete(self, user_id: int) -> None:
        """Permanently delete a user. Transactions and budgets cascade via FK ondelete=CASCADE."""
        raise NotImplementedError


class ITransactionRepository(abc.ABC):
    """
    Transaction Repository Interface.
    Follows Dependency Inversion Principle.
    """

    @abc.abstractmethod
    def add(self, transaction: Transaction) -> Transaction:
        """Persist a new transaction and return the saved instance."""
        raise NotImplementedError

    @abc.abstractmethod
    def get_by_user(self, user_id: int) -> list[Transaction]:
        """Return all non-deleted transactions for a user."""
        raise NotImplementedError

    @abc.abstractmethod
    def get_by_user_page(
        self, user_id: int, offset: int, limit: int,
        start: Optional[date] = None, end: Optional[date] = None,
        category: Optional[BudgetCategory] = None,
    ) -> list[Transaction]:
        """Return one page of non-deleted transactions for a user, newest first,
        optionally limited to transaction dates in [start, end]."""
        raise NotImplementedError

    @abc.abstractmethod
    def count_by_user(
        self, user_id: int, start: Optional[date] = None, end: Optional[date] = None,
        category: Optional[BudgetCategory] = None,
    ) -> int:
        """Return the total count of non-deleted transactions for a user (same date filter)."""
        raise NotImplementedError

    @abc.abstractmethod
    def get_by_user_between(self, user_id: int, start: date, end: date) -> list[Transaction]:
        """Return non-deleted transactions dated within [start, end] (inclusive), newest first."""
        raise NotImplementedError

    @abc.abstractmethod
    def get_by_id(self, transaction_id: int, user_id: int) -> Optional[Transaction]:
        """Return a single non-deleted transaction owned by user_id."""
        raise NotImplementedError

    @abc.abstractmethod
    def update(self, transaction: Transaction) -> Transaction:
        """Persist changes to an existing transaction."""
        raise NotImplementedError

    @abc.abstractmethod
    def delete(self, transaction_id: int, user_id: int) -> bool:
        """Soft-delete a transaction. Returns True on success, False if not found."""
        raise NotImplementedError

    @abc.abstractmethod
    def get_by_idempotency_key(self, user_id: int, key: str) -> Optional[Transaction]:
        """Find the user's non-deleted transaction created with this Idempotency-Key."""
        raise NotImplementedError

    @abc.abstractmethod
    def get_by_mono_transaction_id(self, mono_id: str) -> Optional[Transaction]:
        """Find a transaction by Monobank transaction ID (for deduplication)."""
        raise NotImplementedError


class IBudgetRepository(abc.ABC):
    """Budget Repository Interface. Follows Dependency Inversion Principle."""

    @abc.abstractmethod
    def add(self, budget: Budget) -> Budget:
        """Persist a new budget."""
        raise NotImplementedError

    @abc.abstractmethod
    def get_current(self, user_id: int) -> Optional[Budget]:
        """Return the budget whose period covers today, or None."""
        raise NotImplementedError

    @abc.abstractmethod
    def get_by_id(self, budget_id: int, user_id: int) -> Optional[Budget]:
        """Return budget by id owned by user_id."""
        raise NotImplementedError

    @abc.abstractmethod
    def update(self, budget: Budget) -> Budget:
        """Persist changes to an existing budget."""
        raise NotImplementedError

    @abc.abstractmethod
    def list_by_user(self, user_id: int) -> list[Budget]:
        """Return all of a user's budgets, most recent period first."""
        raise NotImplementedError


class IPlanRepository(abc.ABC):
    """Obligations (fixed monthly payments) and savings goals."""

    @abc.abstractmethod
    def list_obligations(self, user_id: int) -> list[Obligation]:
        raise NotImplementedError

    @abc.abstractmethod
    def add_obligation(self, obligation: Obligation) -> Obligation:
        raise NotImplementedError

    @abc.abstractmethod
    def delete_obligation(self, obligation_id: int, user_id: int) -> bool:
        raise NotImplementedError

    @abc.abstractmethod
    def list_goals(self, user_id: int) -> list[Goal]:
        raise NotImplementedError

    @abc.abstractmethod
    def get_goal(self, goal_id: int, user_id: int) -> Optional[Goal]:
        raise NotImplementedError

    @abc.abstractmethod
    def add_goal(self, goal: Goal) -> Goal:
        raise NotImplementedError

    @abc.abstractmethod
    def update_goal(self, goal: Goal) -> Goal:
        raise NotImplementedError

    @abc.abstractmethod
    def delete_goal(self, goal_id: int, user_id: int) -> bool:
        raise NotImplementedError


class IDeviceTokenRepository(abc.ABC):
    @abc.abstractmethod
    def upsert(self, user_id: int, token: str, language: str = "uk") -> DeviceToken:
        """Register a token for the user; a token moves to the latest user that registers it."""
        raise NotImplementedError

    @abc.abstractmethod
    def list_tokens(self, user_id: int) -> list[str]:
        raise NotImplementedError

    @abc.abstractmethod
    def language_for(self, user_id: int) -> str | None:
        """UI language of the user's most recently registered device, or None without devices."""
        raise NotImplementedError

    @abc.abstractmethod
    def delete(self, token: str, user_id: int | None = None) -> bool:
        """Remove a token (optionally only if it belongs to user_id)."""
        raise NotImplementedError
