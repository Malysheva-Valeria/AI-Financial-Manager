from typing import Any
from datetime import date, datetime, timezone
from fastapi import APIRouter, Depends, Query, HTTPException, status, Response

from app.infrastructure.persistence.user_model import UserModel, TrackingModeEnum
from app.infrastructure.external.monobank_gateway import MonobankGateway
from app.infrastructure.security.encryption_handler import EncryptionHandler
from app.application.services.transaction_service import TransactionService
from app.application.use_cases.transactions.sync_bank_transactions import SyncBankTransactionsUseCase
from app.presentation.api.dependencies import get_current_user, get_transaction_service
from app.presentation.api.v1.schemas.transaction_schema import (
    TransactionCreate,
    TransactionResponse,
    PaginatedTransactionResponse,
    TransactionSummaryResponse,
)

router = APIRouter()


@router.post("/", response_model=TransactionResponse, status_code=status.HTTP_201_CREATED)
async def create_transaction(
    transaction_in: TransactionCreate,
    current_user: UserModel = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """Create a new transaction. Category is auto-predicted by AI if not provided."""
    data = transaction_in.model_dump()
    data["transaction_type"] = data.pop("type")     # rename to match use-case key

    return await service.create_transaction(
        user_id=current_user.id,
        transaction_data=data,
    )


@router.get("/", response_model=PaginatedTransactionResponse)
async def list_transactions(
    page: int = Query(1, ge=1),
    per_page: int = Query(20, ge=1, le=100),
    current_user: UserModel = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """Retrieve paginated transactions for the current user."""
    return await service.get_user_transactions(user_id=current_user.id, page=page, per_page=per_page)


@router.get("/summary", response_model=TransactionSummaryResponse)
async def get_summary(
    start: date = Query(..., description="First day of the range (inclusive)"),
    end: date = Query(..., description="Last day of the range (inclusive)"),
    current_user: UserModel = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """Income/expense totals, expense per 50/30/20 category and per day for a date range."""
    if end < start:
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail="end must not be before start")
    if (end - start).days > 366:
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail="Range must not exceed one year")
    return service.get_summary(current_user.id, start, end)


@router.post("/sync", status_code=status.HTTP_200_OK)
async def sync_monobank_transactions(
    current_user: UserModel = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """
    Manually pull the last 30 days of Monobank transactions for AUTO_MONO users.
    Returns the number of newly created and skipped (duplicate) transactions.
    """
    if current_user.tracking_mode != TrackingModeEnum.AUTO_MONO:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Sync is only available in Monobank AUTO mode",
        )

    if not current_user.mono_token or not current_user.mono_account_id:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Monobank token or account not configured",
        )

    plain_token = EncryptionHandler().decrypt(current_user.mono_token)

    now = datetime.now(tz=timezone.utc)
    from_ts = int(now.timestamp()) - 30 * 24 * 3600  # 30 days ago
    to_ts = int(now.timestamp())

    gateway = MonobankGateway()
    items = await gateway.get_statement(
        token=plain_token,
        account=current_user.mono_account_id,
        from_ts=from_ts,
        to_ts=to_ts,
    )

    use_case = SyncBankTransactionsUseCase(
        transaction_repo=service.transaction_repo,
        transaction_service=service,
    )

    synced = 0
    skipped = 0
    for item in items:
        result = await use_case.execute(user_id=current_user.id, statement_item=item)
        if result is None:
            skipped += 1
        else:
            synced += 1

    return {"synced": synced, "skipped": skipped}


@router.get("/{transaction_id}", response_model=TransactionResponse)
async def get_transaction(
    transaction_id: int,
    current_user: UserModel = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """Get a single transaction (must belong to the current user)."""
    transaction = await service.get_transaction_by_id(transaction_id, current_user.id)
    if not transaction:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Transaction not found")
    return transaction


@router.put("/{transaction_id}", response_model=TransactionResponse)
async def update_transaction(
    transaction_id: int,
    transaction_in: TransactionCreate,
    current_user: UserModel = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """Update an existing transaction."""
    data = transaction_in.model_dump(exclude_unset=True)
    if "type" in data:
        data["transaction_type"] = data.pop("type")

    updated = await service.update_transaction(transaction_id, current_user.id, data)
    if not updated:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Transaction not found")
    return updated


@router.delete("/{transaction_id}", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
async def delete_transaction(
    transaction_id: int,
    current_user: UserModel = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Response:
    """Soft-delete a transaction."""
    success = await service.delete_transaction(transaction_id, current_user.id)
    if not success:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Transaction not found")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
