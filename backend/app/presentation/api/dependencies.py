from functools import lru_cache
from typing import Annotated

from fastapi import Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer
from jose import JWTError, jwt
from pydantic import ValidationError
from sqlmodel import Session

from app.core.config import settings
from app.core.database import engine, get_session                                  # re-exported for endpoints
from app.domain.interfaces.repositories import IDeviceTokenRepository, IUserRepository, ITransactionRepository, IBudgetRepository
from app.domain.interfaces.notification_service import INotificationService
from app.infrastructure.persistence.user_model import UserModel
from app.infrastructure.repositories.sqlalchemy_user_repo import SQLAlchemyUserRepository
from app.infrastructure.repositories.sqlalchemy_transaction_repo import SQLAlchemyTransactionRepository
from app.infrastructure.repositories.sqlalchemy_budget_repo import SQLAlchemyBudgetRepository
from app.infrastructure.external.gemini_ai_service import GeminiAIService
from app.application.services.transaction_service import TransactionService
from app.application.services.budget_service import BudgetService
from app.infrastructure.external.push_notification_service import ApnsConfig, ApnsNotificationService
from app.infrastructure.repositories.sqlalchemy_device_token_repo import SQLAlchemyDeviceTokenRepository
from app.application.services.advisor_service import AdvisorService
from app.application.services.plan_service import PlanService
from app.domain.interfaces.repositories import IPlanRepository
from app.infrastructure.repositories.sqlalchemy_plan_repo import SQLAlchemyPlanRepository

reusable_oauth2 = OAuth2PasswordBearer(
    tokenUrl=f"{settings.api_v1_str}/auth/token"
)


# ---------------------------------------------------------------------------
# User dependencies
# ---------------------------------------------------------------------------

def get_user_repository(session: Session = Depends(get_session)) -> IUserRepository:
    return SQLAlchemyUserRepository(session)


async def get_current_user(
    token: Annotated[str, Depends(reusable_oauth2)],
    user_repo: Annotated[IUserRepository, Depends(get_user_repository)],
) -> UserModel:
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Could not validate credentials",
        headers={"WWW-Authenticate": "Bearer"},
    )
    try:
        payload = jwt.decode(token, settings.secret_key, algorithms=[settings.algorithm])
        email: str = payload.get("sub")
        if email is None:
            raise credentials_exception
    except (JWTError, ValidationError):
        raise credentials_exception

    user = user_repo.get_by_email(email)
    if user is None:
        raise credentials_exception
    return user


# ---------------------------------------------------------------------------
# Transaction dependencies
# ---------------------------------------------------------------------------

def get_transaction_repository(session: Session = Depends(get_session)) -> ITransactionRepository:
    return SQLAlchemyTransactionRepository(session)


class _NoopNotificationService(INotificationService):
    def send_push_notification(self, user_id: str, title: str, body: str) -> None:
        pass


def get_budget_repository(session: Session = Depends(get_session)) -> IBudgetRepository:
    return SQLAlchemyBudgetRepository(session)


def get_budget_service(
    budget_repo: IBudgetRepository = Depends(get_budget_repository),
    transaction_repo: ITransactionRepository = Depends(get_transaction_repository),
) -> BudgetService:
    return BudgetService(budget_repo=budget_repo, transaction_repo=transaction_repo)


def get_ai_service() -> GeminiAIService:
    return GeminiAIService()


@lru_cache(maxsize=1)
def _apns_config() -> ApnsConfig:
    return ApnsConfig.from_settings()


def get_device_token_repository(session: Session = Depends(get_session)) -> IDeviceTokenRepository:
    return SQLAlchemyDeviceTokenRepository(session)


def _delete_token_in_new_session(token: str) -> bool:
    """APNs replies arrive on a background thread, after the request session is gone."""
    with Session(engine) as session:
        return SQLAlchemyDeviceTokenRepository(session).delete(token)


def get_notification_service(
    tokens: IDeviceTokenRepository = Depends(get_device_token_repository),
) -> INotificationService:
    config = _apns_config()
    if not config.is_configured:
        return _NoopNotificationService()
    return ApnsNotificationService(config, tokens.list_tokens, _delete_token_in_new_session)


def get_advisor_service(
    ai: GeminiAIService = Depends(get_ai_service),
    budget: BudgetService = Depends(get_budget_service),
) -> AdvisorService:
    return AdvisorService(ai_service=ai, budget_service=budget)



def get_plan_repository(session: Session = Depends(get_session)) -> IPlanRepository:
    return SQLAlchemyPlanRepository(session)


def get_plan_service(
    plan_repo: IPlanRepository = Depends(get_plan_repository),
    budget_repo: IBudgetRepository = Depends(get_budget_repository),
    transaction_repo: ITransactionRepository = Depends(get_transaction_repository),
    ai: GeminiAIService = Depends(get_ai_service),
    notifications: INotificationService = Depends(get_notification_service),
    tokens: IDeviceTokenRepository = Depends(get_device_token_repository),
) -> PlanService:
    return PlanService(plan_repo, budget_repo, transaction_repo, ai, notifications,
                       settings.notification_language, tokens.language_for)


def get_transaction_service(
    repo: ITransactionRepository = Depends(get_transaction_repository),
    ai: GeminiAIService = Depends(get_ai_service),
    budget: BudgetService = Depends(get_budget_service),
    notifications: INotificationService = Depends(get_notification_service),
    plan: PlanService = Depends(get_plan_service),
) -> TransactionService:
    return TransactionService(
        transaction_repo=repo,
        ai_service=ai,
        budget_service=budget,
        notification_service=notifications,
        spending_alert=plan.check_spending_alert,
    )
