"""
Monobank Webhook Endpoint

Monobank calls POST /api/v1/webhooks/monobank/{webhook_hash} when a new
transaction occurs on the user's account.  The webhook_hash is a unique
per-user token generated when the user switches to AUTO_MONO tracking mode.

Monobank payload shape:
{
  "type": "StatementItem",
  "data": {
    "account": "<account_id>",
    "statementItem": {
      "id": "<mono_tx_id>",
      "time": <unix_timestamp>,
      "description": "...",
      "mcc": 5411,
      "hold": false,
      "amount": -95000,       # kopecks (1/100 UAH), negative = expense
      "currencyCode": 980,    # ISO 4217 numeric
      "balance": 10050000
    }
  }
}

Always respond with HTTP 200 — Monobank retries on any other status.
"""
from typing import Any

from fastapi import APIRouter, Depends, status
from pydantic import BaseModel

from app.domain.interfaces.repositories import IUserRepository
from app.domain.value_objects.tracking_mode import TrackingMode
from app.presentation.api.dependencies import get_transaction_service, get_user_repository
from app.application.services.transaction_service import TransactionService

router = APIRouter()


# ---------------------------------------------------------------------------
# Pydantic models for the incoming Monobank payload
# ---------------------------------------------------------------------------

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


# ---------------------------------------------------------------------------
# Endpoint
# ---------------------------------------------------------------------------

@router.get("/monobank/{webhook_hash}", status_code=status.HTTP_200_OK)
async def monobank_webhook_check(webhook_hash: str) -> Any:
    """Monobank calls the address with GET when a webhook is registered and expects 200.
    The answer is the same for any hash, so it does not reveal which ones exist."""
    return {"status": "ok"}


@router.post("/monobank/{webhook_hash}", status_code=status.HTTP_200_OK)
async def monobank_webhook(
    webhook_hash: str,
    payload: MonobankWebhookPayload,
    user_repo: IUserRepository = Depends(get_user_repository),
    transaction_service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """
    Receives Monobank StatementItem webhook events.

    - Looks up the user by webhook_hash
    - Skips non-StatementItem events (e.g. heartbeat ping)
    - Deduplicates by mono_transaction_id
    - Persists the transaction with AI categorization and budget update
    """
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

    statement = payload.data.statementItem.model_dump()
    result = await transaction_service.import_bank_item(user.id, statement)

    if result is None:
        return {"status": "duplicate", "mono_id": statement.get("id")}

    return {"status": "created", "transaction_id": result.id}
