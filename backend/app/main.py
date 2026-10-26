"""
FastAPI Application Entry Point
Follows Clean Architecture and Dependency Injection patterns
"""
import threading

from fastapi import FastAPI, status
from fastapi.responses import JSONResponse
from sqlalchemy import text
from fastapi.middleware.cors import CORSMiddleware
from contextlib import asynccontextmanager
import structlog
from typing import Dict

from app.core import engine, settings
from app.infrastructure.rate_limit.factory import get_rate_limiter
from app.infrastructure.security.jwt_handler import JwtTokenService
from app.presentation.middleware.error_handler import register_exception_handlers
from app.presentation.middleware.logging_middleware import RequestLoggingMiddleware
from app.presentation.middleware.rate_limiter import RateLimitMiddleware
from app.presentation.api.v1.router import api_router
from app.presentation.api.dependencies import get_ai_service
from app.shared.helpers import set_timezone
from app.shared.logger import configure_logging

configure_logging(settings.debug)
logger = structlog.get_logger()

# Error tracking — inactive (no-op) unless SENTRY_DSN is set in the
# environment. No network calls, no cost, until a real DSN is supplied.
if settings.sentry_dsn:
    import sentry_sdk

    sentry_sdk.init(
        dsn=settings.sentry_dsn,
        environment=settings.environment,
        release=settings.app_version,
        send_default_pii=False,
    )
    logger.info("sentry_enabled", environment=settings.environment)


@asynccontextmanager
async def lifespan(app: FastAPI):
    """
    Lifespan context manager for startup and shutdown events.
    Replaces deprecated @app.on_event decorators.
    """
    # Startup
    set_timezone(settings.app_timezone)
    logger.info(
        "application_startup",
        app_name=settings.app_name,
        version=settings.app_version,
        environment=settings.environment
    )

    # Initialize database connection (will be done in Alembic migrations)
    # For now, just log that we're ready
    logger.info("database_connection_ready", db_host=settings.db_host)

    # Pay the cold-start cost (AI client, imports) now instead of on the first user request.
    try:
        ai = get_ai_service()
        if hasattr(ai, "warm_up"):
            threading.Thread(target=ai.warm_up, daemon=True).start()   # loading the model must not delay startup
    except Exception as exc:  # the app still works without AI
        logger.warning("ai_warmup_failed", error=str(exc))

    yield

    # Shutdown
    logger.info("application_shutdown")


# Initialize FastAPI application
app = FastAPI(
    title=settings.app_name,
    version=settings.app_version,
    description="AI-powered financial management backend with Monobank integration",
    docs_url="/docs" if settings.debug else None,  # Hide docs in production
    redoc_url="/redoc" if settings.debug else None,
    openapi_url="/openapi.json" if settings.debug else None,  # the schema lists every route too
    lifespan=lifespan
)


# Middleware: the last one added is the outermost, so CORS wraps logging wraps rate limiting
API_PREFIX = "/api/v1"

if settings.rate_limit_enabled:
    app.add_middleware(
        RateLimitMiddleware,
        limit_per_minute=settings.rate_limit_per_minute,
        auth_limit_per_minute=settings.auth_rate_limit_per_minute,
        auth_prefix=f"{API_PREFIX}/auth",
        # Never throttle the bank's webhook deliveries (a dropped one is a lost transaction) or health checks
        exempt_prefixes=(f"{API_PREFIX}/webhooks", "/health"),
        limiter=get_rate_limiter(),
        identify_user=JwtTokenService().decode_access_token,
    )

app.add_middleware(RequestLoggingMiddleware)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


register_exception_handlers(app)


# Health check endpoint
def _database_reachable() -> bool:
    try:
        with engine.connect() as connection:
            connection.execute(text("SELECT 1"))
        return True
    except Exception as exc:
        logger.error("health_database_unreachable", error=str(exc))
        return False


@app.get(
    "/health",
    tags=["Health"],
    summary="Health Check",
    description="200 when the API is up and the database answers, 503 when the database does not",
)
def health_check():
    """Used by load balancers and the container healthcheck. The database host is only shown in debug mode."""
    reachable = _database_reachable()
    database = {"status": "connected" if reachable else "unreachable"}
    if settings.debug:
        database["host"] = settings.db_host
    return JSONResponse(
        status_code=status.HTTP_200_OK if reachable else status.HTTP_503_SERVICE_UNAVAILABLE,
        content={
            "status": "healthy" if reachable else "unhealthy",
            "app_name": settings.app_name,
            "version": settings.app_version,
            "environment": settings.environment,
            "database": database,
        },
    )


# Root endpoint
@app.get(
    "/",
    tags=["Root"],
    response_model=Dict[str, str],
    summary="API Root",
    description="Welcome message and API information"
)
async def root() -> Dict[str, str]:
    """Root endpoint with welcome message."""
    return {
        "message": f"Welcome to {settings.app_name} API",
        "version": settings.app_version,
        "docs": "/docs" if settings.debug else "Documentation disabled in production",
        "health": "/health"
    }


app.include_router(api_router, prefix=API_PREFIX)


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(
        "app.main:app",
        host="0.0.0.0",
        port=8000,
        reload=settings.debug,
        log_level="debug" if settings.debug else "info"
    )