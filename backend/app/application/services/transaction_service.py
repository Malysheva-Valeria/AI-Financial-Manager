import structlog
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
from app.domain.errors import DuplicateError
from app.domain.value_objects.budget_category import BudgetCategory

logger = structlog.get_logger()

_LARGE_EXPENSE_THRESHOLD = 1000.0


class TransactionService:
    """Orchestrates transaction use cases, AI categorization, and notifications."""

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

    async def create_transaction(self, user_id: int, dto: CreateTransactionDTO) -> Transaction:
        """Create a transaction. A repeated Idempotency-Key returns the stored one (a retry after a timeout)."""
        if dto.idempotency_key:
            existing = self.transaction_repo.get_by_idempotency_key(user_id, dto.idempotency_key)
            if existing:
                return existing
            try:
                return await self._create(user_id, dto)
            except DuplicateError:  # a concurrent request with the same key won the race
                existing = self.transaction_repo.get_by_idempotency_key(user_id, dto.idempotency_key)
                if existing:
                    return existing
                raise
        return await self._create(user_id, dto)

    async def _create(self, user_id: int, dto: CreateTransactionDTO) -> Transaction:
        if not dto.category:
            category, by_ai = self.categorize_use_case.execute(dto.description or "", dto.amount)
            dto = replace(dto, category=category.value, is_ai_categorized=by_ai)

        with self.uow.transaction():
            saved = await self.create_use_case.execute(user_id, dto)
            await self.budget_service.update_budget_calculations(
                user_id=user_id,
                amount=float(saved.amount),
                category=saved.category.value,
            )
            # Pushes describe committed data: they run only once the transaction has been committed.
            self.uow.after_commit(lambda: self._notify_created(user_id, saved))

        return saved

    def _notify_created(self, user_id: int, saved) -> None:
        if self.spending_alert:
            try:
                self.spending_alert(user_id, saved)
            except Exception as exc:
                logger.error("spending_alert_failed", error=str(exc))

        if float(saved.amount) > _LARGE_EXPENSE_THRESHOLD:
            self.notification_service.send_push_notification(
                user_id=str(user_id),
                title="Large Expense Detected",
                body=f"You spent {saved.amount} on {saved.category.value}.",
            )

    async def import_bank_item(self, user_id: int, statement_item: dict) -> Optional[Transaction]:
        """Save one bank statement item (webhook); None if it was already imported."""
        return await self._bank_sync.execute(user_id, statement_item)

    async def import_bank_items(self, user_id: int, statement_items: list[dict]) -> dict:
        """Save a batch from a statement pull. Every item is its own transaction, so one bad item
        does not undo the others."""
        synced = skipped = 0
        for item in statement_items:
            if await self.import_bank_item(user_id, item) is None:
                skipped += 1
            else:
                synced += 1
        return {"synced": synced, "skipped": skipped}

    async def get_user_transactions(
        self, user_id: int, page: int = 1, per_page: int = 20,
        start: Optional[date] = None, end: Optional[date] = None,
        category: Optional[BudgetCategory] = None,
    ) -> Page[Transaction]:
        transactions, total = await self.list_use_case.execute(
            user_id=user_id, page=page, per_page=per_page, start=start, end=end, category=category
        )
        return Page(items=transactions, total=total, page=page, per_page=per_page)

    async def get_transaction_by_id(self, transaction_id: int, user_id: int) -> Optional[Transaction]:
        return self.transaction_repo.get_by_id(transaction_id, user_id)

    async def update_transaction(
        self, transaction_id: int, user_id: int, dto: UpdateTransactionDTO
    ) -> Optional[Transaction]:
        with self.uow.transaction():
            return self.update_use_case.execute(transaction_id, user_id, dto)

    async def delete_transaction(self, transaction_id: int, user_id: int) -> bool:
        with self.uow.transaction():
            return self.transaction_repo.delete(transaction_id, user_id)

    def get_summary(self, user_id: int, start: date, end: date) -> dict:
        return SpendingSummaryUseCase(self.transaction_repo).execute(user_id, start, end)
