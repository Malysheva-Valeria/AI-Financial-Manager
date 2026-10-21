import structlog
from datetime import date
from typing import Optional

from app.domain.interfaces.repositories import ITransactionRepository
from app.domain.interfaces.ai_service import IAIAdvisor
from app.domain.interfaces.notification_service import INotificationService
from app.application.services.budget_service import BudgetService
from app.application.use_cases.transactions.create_transaction import CreateTransactionUseCase
from app.application.use_cases.transactions.list_transactions import ListTransactionsUseCase
from app.application.use_cases.transactions.spending_summary import SpendingSummaryUseCase
from app.infrastructure.persistence.transaction_model import TransactionModel

logger = structlog.get_logger()

_LARGE_EXPENSE_THRESHOLD = 1000.0


def _to_response_dict(t: TransactionModel) -> dict:
    """Serialize TransactionModel to a dict matching TransactionResponse schema."""
    return {
        "id": str(t.id),
        "user_id": str(t.user_id),
        "type": t.transaction_type.value,
        "amount": float(t.amount),
        "currency": t.currency,
        "source": t.source.value,
        "category": t.category.value,
        "description": t.description or None,
        "transaction_date": t.transaction_date.isoformat() if t.transaction_date else None,
        "monobank_transaction_id": t.mono_transaction_id,
        "is_deleted": t.deleted_at is not None,
        "created_at": t.created_at.isoformat(),
        "updated_at": t.created_at.isoformat(),
        "is_ai_categorized": t.is_ai_categorized,
        "payment_method": t.payment_method,
    }


class TransactionService:
    """Orchestrates transaction use cases, AI categorization, and notifications."""

    def __init__(
        self,
        transaction_repo: ITransactionRepository,
        ai_service: IAIAdvisor,
        budget_service: BudgetService,
        notification_service: INotificationService,
        spending_alert=None,
    ):
        self.spending_alert = spending_alert
        self.transaction_repo = transaction_repo
        self.ai_service = ai_service
        self.budget_service = budget_service
        self.notification_service = notification_service
        self.create_use_case = CreateTransactionUseCase(transaction_repo)
        self.list_use_case = ListTransactionsUseCase(transaction_repo)

    async def create_transaction(self, user_id: int, transaction_data: dict) -> dict:
        transaction_data["user_id"] = user_id

        if not transaction_data.get("category"):
            description = transaction_data.get("description", "")
            amount = transaction_data.get("amount", 0.0)
            predicted = await self._categorize(description, amount)
            transaction_data["category"] = predicted or "NEEDS"
            transaction_data["is_ai_categorized"] = predicted is not None

        saved = await self.create_use_case.execute(transaction_data)

        await self.budget_service.update_budget_calculations(
            user_id=user_id,
            amount=float(saved.amount),
            category=saved.category.value,
        )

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

        return _to_response_dict(saved)

    async def get_user_transactions(self, user_id: int, page: int = 1, per_page: int = 20) -> dict:
        transactions, total = await self.list_use_case.execute(
            user_id=user_id, page=page, per_page=per_page
        )
        total_pages = max(1, -(-total // per_page))  # ceiling division
        return {
            "items": [_to_response_dict(t) for t in transactions],
            "total": total,
            "page": page,
            "per_page": per_page,
            "total_pages": total_pages,
        }

    async def get_transaction_by_id(self, transaction_id: int, user_id: int) -> Optional[dict]:
        t = self.transaction_repo.get_by_id(transaction_id, user_id)
        return _to_response_dict(t) if t else None

    async def update_transaction(self, transaction_id: int, user_id: int, update_data: dict) -> Optional[dict]:
        t = self.transaction_repo.get_by_id(transaction_id, user_id)
        if not t:
            return None

        # Bank-imported rows mirror the statement: amount and date are not user-editable.
        is_bank_row = t.mono_transaction_id is not None
        if "amount" in update_data and not is_bank_row:
            t.amount = update_data["amount"]
        if "description" in update_data:
            t.description = update_data["description"]
        if "category" in update_data:
            from app.application.use_cases.transactions.create_transaction import _CATEGORY_MAP
            raw = str(update_data["category"]).upper()
            t.category = _CATEGORY_MAP.get(raw, t.category)
        if update_data.get("payment_method") in ("CARD", "CASH"):
            t.payment_method = update_data["payment_method"]
        if "transaction_date" in update_data and not is_bank_row:
            t.transaction_date = update_data["transaction_date"]

        saved = self.transaction_repo.update(t)
        return _to_response_dict(saved)

    async def delete_transaction(self, transaction_id: int, user_id: int) -> bool:
        return self.transaction_repo.delete(transaction_id, user_id)

    async def _categorize(self, description: str, amount: float) -> Optional[str]:
        try:
            return self.ai_service.predict_category(description=description, amount=amount)
        except Exception as exc:
            logger.warning("ai_categorization_failed", error=str(exc))
            return None

    def get_summary(self, user_id: int, start: date, end: date) -> dict:
        return SpendingSummaryUseCase(self.transaction_repo).execute(user_id, start, end)
