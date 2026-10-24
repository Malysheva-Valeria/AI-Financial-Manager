"""Uniform JSON error bodies for application errors and unexpected failures."""
import structlog
from fastapi import FastAPI, Request, status
from fastapi.responses import JSONResponse

from app.core.config import settings
from app.core.exceptions import AppException
from app.domain.errors import DomainValidationError
from app.presentation.api.v1.schemas.common import ErrorResponse
from app.shared.helpers import mask_path

logger = structlog.get_logger()


def _body(message: str, details: dict, path: str) -> dict:
    return ErrorResponse(error=message, details=details, path=path).model_dump()


def register_exception_handlers(app: FastAPI) -> None:
    @app.exception_handler(AppException)
    async def app_exception_handler(request: Request, exc: AppException):
        logger.error(
            "application_error",
            error=exc.message,
            status_code=exc.status_code,
            details=exc.details,
            path=mask_path(request.url.path),
        )
        return JSONResponse(
            status_code=exc.status_code,
            content=_body(exc.message, exc.details, str(request.url.path)),
        )

    @app.exception_handler(DomainValidationError)
    async def domain_validation_handler(request: Request, exc: DomainValidationError):
        """A business rule was broken by the request: the client can fix it, so it is a 422, not a 500."""
        logger.info("domain_rule_violated", error=str(exc), path=mask_path(request.url.path))
        return JSONResponse(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            content=_body(str(exc), {}, str(request.url.path)),
        )

    @app.exception_handler(Exception)
    async def general_exception_handler(request: Request, exc: Exception):
        logger.exception("unexpected_error", error=str(exc), path=mask_path(request.url.path))
        return JSONResponse(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            content=_body(
                "Internal server error",
                {} if not settings.debug else {"message": str(exc)},
                str(request.url.path),
            ),
        )
