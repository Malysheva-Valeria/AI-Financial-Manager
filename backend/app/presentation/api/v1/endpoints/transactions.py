from typing import Any, Optional
from datetime import date, datetime, timezone
from fastapi import APIRouter, Depends, Header, Query, HTTPException, status, Response
from fastapi.concurrency import run_in_threadpool

from app.application.dto.transaction_dto import CreateTransactionDTO, UpdateTransactionDTO
from app.domain.entities import User
from app.domain.value_objects.tracking_mode import TrackingMode
from app.domain.value_objects.budget_category import BudgetCategory
from app.domain.interfaces.payment_gateway import IPaymentGateway
from app.domain.interfaces.encryption_service import IEncryptionService
from app.application.services.transaction_service import TransactionService
from app.presentation.api.dependencies import (
    get_payment_gateway, get_current_user, get_encryption_service, get_transaction_service,
)
from app.presentation.api.v1.schemas.transaction_schema import (
    TransactionCreate,
    TransactionResponse,
    PaginatedTransactionResponse,
    TransactionSummaryResponse,
)

router = APIRouter()

# Sync endpoints run in the thread pool; /sync is async for the bank call.


@router.post("/", response_model=TransactionResponse, status_code=status.HTTP_201_CREATED)
def create_transaction(
    transaction_in: TransactionCreate,
    idempotency_key: Optional[str] = Header(None, alias="Idempotency-Key", min_length=8, max_length=64,
                                            pattern=r"^[A-Za-z0-9_-]+$"),
    current_user: User = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """Create a transaction; category is predicted when omitted.
    Idempotency-Key makes retries return the original transaction."""
    dto = CreateTransactionDTO(
        amount=transaction_in.amount,
        description=transaction_in.description,
        transaction_type=transaction_in.type,
        category=transaction_in.category,
        currency=transaction_in.currency,
        source=transaction_in.source,
        payment_method=transaction_in.payment_method,
        transaction_date=transaction_in.transaction_date,
        idempotency_key=idempotency_key,
        subcategory=transaction_in.subcategory,
    )
    return TransactionResponse.from_entity(service.create_transaction(user_id=current_user.id, dto=dto))


@router.get("/", response_model=PaginatedTransactionResponse)
def list_transactions(
    page: int = Query(1, ge=1),
    per_page: int = Query(20, ge=1, le=100),
    start_date: Optional[date] = Query(None, description="First transaction date (inclusive)"),
    end_date: Optional[date] = Query(None, description="Last transaction date (inclusive)"),
    category: Optional[str] = Query(None, pattern="^(?i:needs|wants|savings)$",
                                    description="Only this 50/30/20 bucket: NEEDS, WANTS or SAVINGS"),
    current_user: User = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """Retrieve paginated transactions for the current user, newest first."""
    if start_date and end_date and end_date < start_date:
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail="end_date must not be before start_date")
    return PaginatedTransactionResponse.from_page(
        service.get_user_transactions(
            user_id=current_user.id, page=page, per_page=per_page, start=start_date, end=end_date,
            category=BudgetCategory(category.upper()) if category else None,
        )
    )


@router.get("/summary", response_model=TransactionSummaryResponse)
def get_summary(
    start: date = Query(..., description="First day of the range (inclusive)"),
    end: date = Query(..., description="Last day of the range (inclusive)"),
    current_user: User = Depends(get_current_user),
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
    current_user: User = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
    encryption: IEncryptionService = Depends(get_encryption_service),
    gateway: IPaymentGateway = Depends(get_payment_gateway),
) -> Any:
    """Import the last 30 days of Monobank transactions."""
    if current_user.tracking_mode != TrackingMode.AUTO_MONO:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Sync is only available in Monobank AUTO mode",
        )

    if not current_user.mono_token or not current_user.mono_account_id:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Monobank token or account not configured",
        )

    plain_token = encryption.decrypt(current_user.mono_token)

    now = datetime.now(tz=timezone.utc)
    from_ts = int(now.timestamp()) - 30 * 24 * 3600  # 30 days ago
    to_ts = int(now.timestamp())

    items = await gateway.get_statement(
        token=plain_token,
        account=current_user.mono_account_id,
        from_ts=from_ts,
        to_ts=to_ts,
    )

    # The import is blocking database work: keep it off the event loop.
    return await run_in_threadpool(service.import_bank_items, current_user.id, items)


@router.get("/{transaction_id}", response_model=TransactionResponse)
def get_transaction(
    transaction_id: int,
    current_user: User = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """Get a single transaction (must belong to the current user)."""
    transaction = service.get_transaction_by_id(transaction_id, current_user.id)
    if not transaction:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Transaction not found")
    return TransactionResponse.from_entity(transaction)


@router.put("/{transaction_id}", response_model=TransactionResponse)
def update_transaction(
    transaction_id: int,
    transaction_in: TransactionCreate,
    current_user: User = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Any:
    """Update an existing transaction."""
    dto = UpdateTransactionDTO(
        amount=transaction_in.amount,
        description=transaction_in.description,
        category=transaction_in.category,
        payment_method=transaction_in.payment_method,
        transaction_date=transaction_in.transaction_date,
        subcategory=transaction_in.subcategory,
    )
    updated = service.update_transaction(transaction_id, current_user.id, dto)
    if not updated:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Transaction not found")
    return TransactionResponse.from_entity(updated)


@router.delete("/{transaction_id}", status_code=status.HTTP_204_NO_CONTENT, response_class=Response)
def delete_transaction(
    transaction_id: int,
    current_user: User = Depends(get_current_user),
    service: TransactionService = Depends(get_transaction_service),
) -> Response:
    """Soft-delete a transaction."""
    success = service.delete_transaction(transaction_id, current_user.id)
    if not success:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Transaction not found")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
