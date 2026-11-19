import structlog
from copy import copy
from dataclasses import replace
from datetime import date
from typing import Optional

from app.domain.interfaces.repositories import ITransactionRepository
from app.domain.interfaces.ai_service import IAIAdvisor
from app.domain.interfaces.notification_service import INotificationService
from app.domain.interfaces.unit_of_work import IUnitOfWork
from app.application.services.budget_service import BudgetService
from app.application.dto.page import Page
from app.application.dto.transaction_dto import CreateTransactionDTO, UpdateTransactionDTO
from app.application.use_cases.transactions.categorize_transaction import CategorizeTransactionUseCase
from app.application.use_cases.transactions.create_transaction import CreateTransactionUseCase
from app.application.use_cases.transactions.sync_bank_transactions import SyncBankTransactionsUseCase
from app.application.use_cases.transactions.update_transaction import UpdateTransactionUseCase
from app.application.use_cases.transactions.list_transactions import ListTransactionsUseCase
from app.application.use_cases.transactions.spending_summary import SpendingSummaryUseCase
from app.domain.entities import Transaction
from app.domain.errors import ConflictError, DuplicateError
from app.domain.value_objects.budget_category import BudgetCategory

logger = structlog.get_logger()


class TransactionService:
    """Transaction use cases, AI categorisation and alerts."""

    def __init__(
        self,
        transaction_repo: ITransactionRepository,
        ai_service: IAIAdvisor,
        budget_service: BudgetService,
        notification_service: INotificationService,
        spending_alert=None,
        *,
        uow: IUnitOfWork,
    ):
        self.uow = uow
        self.spending_alert = spending_alert
        self.transaction_repo = transaction_repo
        self.ai_service = ai_service
        self.budget_service = budget_service
        self.notification_service = notification_service
        self.categorize_use_case = CategorizeTransactionUseCase(ai_service)
        self.create_use_case = CreateTransactionUseCase(transaction_repo)
        self.update_use_case = UpdateTransactionUseCase(transaction_repo)
        self._bank_sync = SyncBankTransactionsUseCase(transaction_repo, self.create_transaction)
        self.list_use_case = ListTransactionsUseCase(transaction_repo)

    def create_transaction(self, user_id: int, dto: CreateTransactionDTO, notify: bool = True) -> Transaction:
        """Create a transaction; a repeated Idempotency-Key returns the stored one (409 if deleted)."""
        if dto.idempotency_key:
            existing = self.transaction_repo.get_by_idempotency_key(user_id, dto.idempotency_key)
            if existing:
                return self._replayed(existing)
            try:
                return self._create(user_id, dto, notify)
            except DuplicateError:  # a concurrent request with the same key won the race
                existing = self.transaction_repo.get_by_idempotency_key(user_id, dto.idempotency_key)
                if existing:
                    return self._replayed(existing)
                raise
        return self._create(user_id, dto, notify)

    @staticmethod
    def _replayed(existing: Transaction) -> Transaction:
        if existing.is_deleted:
            raise ConflictError("The transaction created with this Idempotency-Key has been deleted")
        return existing

    def _create(self, user_id: int, dto: CreateTransactionDTO, notify: bool = True) -> Transaction:
        if not dto.category:
            self.uow.release()   # the model may think for up to a minute: do not hold a pooled connection meanwhile
            category, by_ai = self.categorize_use_case.execute(dto.description or "", dto.amount)
            dto = replace(dto, category=category.value, is_ai_categorized=by_ai)

        with self.uow.transaction():
            saved = self.create_use_case.execute(user_id, dto)
            # Pushes describe committed data: they run only once the transaction has been committed.
            if notify:
                self.uow.after_commit(lambda: self._notify(user_id, saved))

        return saved

    def _notify(self, user_id: int, saved: Transaction, previous: Optional[Transaction] = None) -> None:
        if self.spending_alert:
            try:
                if previous is None:
                    self.spending_alert(user_id, saved)
                else:
                    self.spending_alert(user_id, saved, previous=previous)
            except Exception as exc:
                logger.error("spending_alert_failed", error=str(exc))

    def import_bank_item(self, user_id: int, statement_item: dict) -> Optional[Transaction]:
        """Save one bank statement item; None if already imported."""
        return self._bank_sync.execute(user_id, statement_item)

    def import_bank_items(self, user_id: int, statement_items: list[dict]) -> dict:
        """Save a batch from a statement pull. Every item is its own transaction, so one bad item
        does not undo the others. A batch covers up to 30 days back: no push per item."""
        synced = skipped = 0
        for item in statement_items:
            if self._bank_sync.execute(user_id, item, notify=False) is None:
                skipped += 1
            else:
                synced += 1
        return {"synced": synced, "skipped": skipped}

    def get_user_transactions(
        self, user_id: int, page: int = 1, per_page: int = 20,
        start: Optional[date] = None, end: Optional[date] = None,
        category: Optional[BudgetCategory] = None,
    ) -> Page[Transaction]:
        transactions, total = self.list_use_case.execute(
            user_id=user_id, page=page, per_page=per_page, start=start, end=end, category=category
        )
        return Page(items=transactions, total=total, page=page, per_page=per_page)

    def get_transaction_by_id(self, transaction_id: int, user_id: int) -> Optional[Transaction]:
        return self.transaction_repo.get_by_id(transaction_id, user_id)

    def update_transaction(
        self, transaction_id: int, user_id: int, dto: UpdateTransactionDTO
    ) -> Optional[Transaction]:
        # Pre-edit version, so alerts fire only on a real threshold crossing.
        current = self.transaction_repo.get_by_id(transaction_id, user_id)
        previous = copy(current) if current is not None else None
        with self.uow.transaction():
            updated = self.update_use_case.execute(transaction_id, user_id, dto)
            if updated is not None:
                self.uow.after_commit(lambda: self._notify(user_id, updated, previous))
            return updated

    def delete_transaction(self, transaction_id: int, user_id: int) -> bool:
        with self.uow.transaction():
            return self.transaction_repo.delete(transaction_id, user_id)

    def get_summary(self, user_id: int, start: date, end: date) -> dict:
        """Totals in the currency of the current budget (UAH without one): other currencies are not added up."""
        budget = self.budget_service.get_current_budget(user_id)
        currency = budget.currency if budget else "UAH"
        return SpendingSummaryUseCase(self.transaction_repo).execute(user_id, start, end, currency)
