from functools import lru_cache
from typing import Annotated

from fastapi import Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer
from sqlmodel import Session

from app.core.config import settings
from app.core.database import engine, get_session                                  # re-exported for endpoints
from app.domain.interfaces.repositories import (
    IBudgetRepository, IDeviceTokenRepository, IRefreshTokenRepository, ITransactionRepository, IUserRepository,
)
from app.domain.errors import InvalidTokenError
from app.domain.interfaces.payment_gateway import IPaymentGateway
from app.domain.interfaces.encryption_service import IEncryptionService
from app.domain.interfaces.notification_service import INotificationService
from app.domain.interfaces.password_hasher import IPasswordHasher
from app.domain.interfaces.token_service import ITokenService
from app.domain.interfaces.unit_of_work import IUnitOfWork
from app.domain.entities import User
from app.infrastructure.persistence.unit_of_work import SQLAlchemyUnitOfWork
from app.infrastructure.repositories.sqlalchemy_user_repo import SQLAlchemyUserRepository
from app.infrastructure.repositories.sqlalchemy_refresh_token_repo import SQLAlchemyRefreshTokenRepository
from app.application.use_cases.auth.session_tokens import SessionTokens
from app.infrastructure.repositories.sqlalchemy_transaction_repo import SQLAlchemyTransactionRepository
from app.infrastructure.repositories.sqlalchemy_budget_repo import SQLAlchemyBudgetRepository
from app.domain.interfaces.rate_limiter import IRateLimiter
from app.infrastructure.rate_limit.factory import get_rate_limiter
from app.infrastructure.external.llm_advisor import LLMAdvisor, RulesOnlyAdvisor
from app.infrastructure.external.ollama_ai_service import OllamaAIService
from app.infrastructure.external.monobank_gateway import MonobankGateway
from app.infrastructure.security.encryption_handler import EncryptionHandler
from app.infrastructure.security.jwt_handler import JwtTokenService
from app.infrastructure.security.password_hasher import BcryptPasswordHasher
from app.application.services.transaction_service import TransactionService
from app.application.services.budget_service import BudgetService
from app.infrastructure.external.push_notification_service import ApnsConfig, ApnsNotificationService
from app.infrastructure.repositories.sqlalchemy_device_token_repo import SQLAlchemyDeviceTokenRepository
from app.application.services.advisor_service import AdvisorService
from app.application.services.plan_chat_service import PlanChatService
from app.application.services.plan_service import NoActiveBudget, PlanService
from app.application.services.user_service import UserService
from app.domain.interfaces.repositories import IPlanRepository
from app.infrastructure.repositories.sqlalchemy_plan_repo import SQLAlchemyPlanRepository
from app.application.use_cases.auth.password_reset import PasswordReset
from app.domain.interfaces.email_sender import IEmailSender
from app.infrastructure.external.email_sender import LogEmailSender, SmtpEmailSender
from app.infrastructure.repositories.sqlalchemy_password_reset_repo import SQLAlchemyPasswordResetRepository
from app.infrastructure.repositories.sqlalchemy_chat_history_repo import SQLAlchemyChatHistoryRepository

reusable_oauth2 = OAuth2PasswordBearer(
    tokenUrl=f"{settings.api_v1_str}/auth/token"
)


# User dependencies

def get_unit_of_work(session: Session = Depends(get_session)) -> IUnitOfWork:
    """One per request, on the same session as the repositories."""
    return SQLAlchemyUnitOfWork(session)


def get_user_repository(session: Session = Depends(get_session)) -> IUserRepository:
    return SQLAlchemyUserRepository(session)


def get_password_hasher() -> IPasswordHasher:
    return BcryptPasswordHasher()


def get_token_service() -> ITokenService:
    return JwtTokenService()


def get_refresh_token_repository(session: Session = Depends(get_session)) -> IRefreshTokenRepository:
    return SQLAlchemyRefreshTokenRepository(session)


def get_session_tokens(
    users: IUserRepository = Depends(get_user_repository),
    refresh_tokens: IRefreshTokenRepository = Depends(get_refresh_token_repository),
    tokens: ITokenService = Depends(get_token_service),
    uow: IUnitOfWork = Depends(get_unit_of_work),
) -> SessionTokens:
    return SessionTokens(users, refresh_tokens, tokens, uow)


def get_current_user(
    token: Annotated[str, Depends(reusable_oauth2)],
    sessions: Annotated[SessionTokens, Depends(get_session_tokens)],
) -> User:
    """A plain `def`: the user lookup is a blocking database call, so FastAPI runs it in the thread pool."""
    try:
        return sessions.authenticate(token)
    except InvalidTokenError:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Could not validate credentials",
            headers={"WWW-Authenticate": "Bearer"},
        )


# Transaction dependencies

def get_transaction_repository(session: Session = Depends(get_session)) -> ITransactionRepository:
    return SQLAlchemyTransactionRepository(session)


class _NoopNotificationService(INotificationService):
    def send_push_notification(self, user_id: str, title: str, body: str) -> None:
        pass


def get_budget_repository(session: Session = Depends(get_session)) -> IBudgetRepository:
    return SQLAlchemyBudgetRepository(session)


def get_encryption_service() -> IEncryptionService:
    return EncryptionHandler()


def get_payment_gateway() -> IPaymentGateway:
    return MonobankGateway()


def get_login_limiter() -> IRateLimiter:
    """Counts sign-in attempts per account, so one address (or a proxy that hides it) cannot guess a password."""
    return get_rate_limiter()


@lru_cache(maxsize=1)
def get_ai_service() -> LLMAdvisor:
    # one instance: shared circuit breaker and Redis probe
    if settings.ai_provider == "ollama":
        return OllamaAIService()
    return RulesOnlyAdvisor()


@lru_cache(maxsize=1)
def _apns_config() -> ApnsConfig:
    return ApnsConfig.from_settings()


def get_device_token_repository(session: Session = Depends(get_session)) -> IDeviceTokenRepository:
    return SQLAlchemyDeviceTokenRepository(session)


def get_user_service(
    users: IUserRepository = Depends(get_user_repository),
    tokens: IDeviceTokenRepository = Depends(get_device_token_repository),
    encryption: IEncryptionService = Depends(get_encryption_service),
    gateway: IPaymentGateway = Depends(get_payment_gateway),
    uow: IUnitOfWork = Depends(get_unit_of_work),
) -> UserService:
    return UserService(users, tokens, encryption, gateway, uow=uow)


def _delete_token_in_new_session(token: str) -> bool:
    """APNs replies arrive on a background thread, after the request session is gone."""
    with Session(engine) as session:
        with SQLAlchemyUnitOfWork(session).transaction():
            return SQLAlchemyDeviceTokenRepository(session).delete(token)


def get_notification_service(
    tokens: IDeviceTokenRepository = Depends(get_device_token_repository),
) -> INotificationService:
    config = _apns_config()
    if not config.is_configured:
        return _NoopNotificationService()
    return ApnsNotificationService(config, tokens.list_tokens, _delete_token_in_new_session)



def get_plan_repository(session: Session = Depends(get_session)) -> IPlanRepository:
    return SQLAlchemyPlanRepository(session)


def get_plan_service(
    plan_repo: IPlanRepository = Depends(get_plan_repository),
    budget_repo: IBudgetRepository = Depends(get_budget_repository),
    transaction_repo: ITransactionRepository = Depends(get_transaction_repository),
    ai: LLMAdvisor = Depends(get_ai_service),
    notifications: INotificationService = Depends(get_notification_service),
    tokens: IDeviceTokenRepository = Depends(get_device_token_repository),
    uow: IUnitOfWork = Depends(get_unit_of_work),
    users: IUserRepository = Depends(get_user_repository),
) -> PlanService:
    def income_mode_for(user_id: int):
        user = users.get_by_id(user_id)
        return user.income_mode if user else None

    return PlanService(plan_repo, budget_repo, transaction_repo, ai, notifications,
                       settings.notification_language, tokens.language_for, uow=uow,
                       income_mode_for=income_mode_for)


def _plan_or_none(plans: PlanService):
    def get_plan(user_id: int):
        try:
            return plans.get_plan(user_id)
        except NoActiveBudget:
            return None
    return get_plan


def get_budget_service(
    budget_repo: IBudgetRepository = Depends(get_budget_repository),
    transaction_repo: ITransactionRepository = Depends(get_transaction_repository),
    plans: PlanService = Depends(get_plan_service),
    uow: IUnitOfWork = Depends(get_unit_of_work),
) -> BudgetService:
    return BudgetService(
        budget_repo=budget_repo, transaction_repo=transaction_repo, uow=uow, get_plan=_plan_or_none(plans)
    )


def get_advisor_service(
    ai: LLMAdvisor = Depends(get_ai_service),
    budget: BudgetService = Depends(get_budget_service),
    uow: IUnitOfWork = Depends(get_unit_of_work),
) -> AdvisorService:
    return AdvisorService(ai_service=ai, budget_service=budget, uow=uow)


def get_plan_chat_service(
    plans: PlanService = Depends(get_plan_service),
    ai: LLMAdvisor = Depends(get_ai_service),
    uow: IUnitOfWork = Depends(get_unit_of_work),
    session: Session = Depends(get_session),
) -> PlanChatService:
    return PlanChatService(plans, ai, uow, SQLAlchemyChatHistoryRepository(session))


def get_transaction_service(
    repo: ITransactionRepository = Depends(get_transaction_repository),
    ai: LLMAdvisor = Depends(get_ai_service),
    budget: BudgetService = Depends(get_budget_service),
    notifications: INotificationService = Depends(get_notification_service),
    plan: PlanService = Depends(get_plan_service),
    uow: IUnitOfWork = Depends(get_unit_of_work),
) -> TransactionService:
    return TransactionService(
        transaction_repo=repo,
        ai_service=ai,
        budget_service=budget,
        notification_service=notifications,
        spending_alert=plan.check_spending_alert,
        uow=uow,
    )


def get_email_sender() -> IEmailSender:
    if settings.smtp_host:
        return SmtpEmailSender(
            settings.smtp_host, settings.smtp_port, settings.smtp_user, settings.smtp_password,
            settings.smtp_from or settings.smtp_user or "no-reply@localhost",
        )
    return LogEmailSender(show_body=settings.password_reset_log_codes)


def get_password_reset(
    users: IUserRepository = Depends(get_user_repository),
    refresh_tokens: IRefreshTokenRepository = Depends(get_refresh_token_repository),
    hasher: IPasswordHasher = Depends(get_password_hasher),
    email: IEmailSender = Depends(get_email_sender),
    uow: IUnitOfWork = Depends(get_unit_of_work),
    session: Session = Depends(get_session),
) -> PasswordReset:
    return PasswordReset(
        users, SQLAlchemyPasswordResetRepository(session), refresh_tokens, hasher, email, uow,
        code_key=settings.secret_key,
    )
