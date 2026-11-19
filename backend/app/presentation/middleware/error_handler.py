"""Uniform JSON error bodies for application errors and unexpected failures."""
import math

import structlog
from fastapi import FastAPI, Request, status
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from app.core.config import settings
from app.core.exceptions import AppException
from app.domain.errors import ConflictError, DomainValidationError, DuplicateError
from app.presentation.api.v1.schemas.common import ErrorResponse
from app.shared.helpers import mask_path

logger = structlog.get_logger()


def _body(message: str, details: dict, path: str) -> dict:
    return ErrorResponse(error=message, details=details, path=path).model_dump()


def _json_safe(value):
    """NaN / Infinity are not JSON: a request that sent them must still get its 422, not a 500."""
    if isinstance(value, float) and not math.isfinite(value):
        return str(value)
    if isinstance(value, dict):
        return {k: _json_safe(v) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [_json_safe(v) for v in value]
    return value


def register_exception_handlers(app: FastAPI) -> None:
    @app.exception_handler(RequestValidationError)
    async def request_validation_handler(request: Request, exc: RequestValidationError):
        """Same body as FastAPI's default ({"detail": [...]}), made JSON-safe."""
        return JSONResponse(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            content={"detail": _json_safe(jsonable_encoder(exc.errors()))},
        )

    @app.exception_handler(ConflictError)
    async def conflict_handler(request: Request, exc: ConflictError):
        logger.info("conflict", error=str(exc), path=mask_path(request.url.path))
        return JSONResponse(status_code=status.HTTP_409_CONFLICT, content={"detail": str(exc)})

    @app.exception_handler(DuplicateError)
    async def duplicate_handler(request: Request, exc: DuplicateError):
        """A unique/check constraint fired: a conflict with stored data. The database text stays in the log."""
        logger.warning("integrity_conflict", path=mask_path(request.url.path))
        return JSONResponse(status_code=status.HTTP_409_CONFLICT,
                            content={"detail": "This conflicts with data that is already stored"})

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
        """Domain rule violation: the client can fix it, so 422."""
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
