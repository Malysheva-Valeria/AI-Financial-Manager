"""Monobank webhook: receives new statement items per user.
Always answers 200, since the bank disables failing webhooks."""
from typing import Any

from fastapi import APIRouter, Depends, status
from pydantic import BaseModel

from app.domain.interfaces.repositories import IUserRepository
from app.domain.value_objects.tracking_mode import TrackingMode
from app.presentation.api.dependencies import get_transaction_service, get_user_repository
from app.application.services.transaction_service import TransactionService

router = APIRouter()


# Monobank payload models

class StatementItem(BaseModel):
    id: str
    time: int
    description: str | None = None
    mcc: int = 0
    originalMcc: int | None = None
    hold: bool = False
    amount: int = 0
    operationAmount: int | None = None
    currencyCode: int = 980
    commissionRate: int = 0
    cashbackAmount: int = 0
    balance: int = 0
    comment: str | None = None
    receiptId: str | None = None


class WebhookData(BaseModel):
    account: str
    statementItem: StatementItem


class MonobankWebhookPayload(BaseModel):
    type: str
    data: WebhookData


# Endpoints

@router.get("/monobank/{webhook_hash}", status_code=status.HTTP_200_OK)
async def monobank_webhook_check(webhook_hash: str) -> Any:
    """Monobank calls the address with GET when a webhook is registered and expects 200.
    The answer is the same for any hash, so it does not reveal which ones exist."""
    return {"status": "ok"}


@router.post("/monobank/{webhook_hash}", status_code=status.HTTP_200_OK)
def monobank_webhook(
    webhook_hash: str,
    payload: MonobankWebhookPayload,
    user_repo: IUserRepository = Depends(get_user_repository),
    transaction_service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """Import a Monobank StatementItem event for the matching user."""
    # Monobank sends a ping with type "StatementItem" but also validation pings;
    # skip anything that isn't a real statement item
    if payload.type != "StatementItem":
        return {"status": "ignored", "reason": "not a StatementItem"}

    # Resolve user by webhook_hash
    user = user_repo.get_by_webhook_hash(webhook_hash)

    if user and user.tracking_mode != TrackingMode.AUTO_MONO:
        return {"status": "ignored", "reason": "bank import is off for this user"}

    if not user:
        # Return 200 to prevent Monobank from retrying; the hash is simply unknown
        return {"status": "ignored", "reason": "unknown webhook_hash"}

    # The bank reports every account of the client (jars, currency cards); only the tracked one is imported,
    # exactly like the manual sync.
    if user.mono_account_id and payload.data.account != user.mono_account_id:
        return {"status": "ignored", "reason": "not the tracked account"}

    statement = payload.data.statementItem.model_dump()
    if not statement.get("amount"):
        # Zero amount: acknowledge so the bank does not retry.
        return {"status": "ignored", "reason": "zero amount"}
    result = transaction_service.import_bank_item(user.id, statement)

    if result is None:
        return {"status": "duplicate", "mono_id": statement.get("id")}

    return {"status": "created", "transaction_id": result.id}
