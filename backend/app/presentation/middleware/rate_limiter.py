"""Per-client request throttling.

The counting lives behind IRateLimiter (in memory for one process, Redis when several workers or instances
must share a count; see infrastructure/rate_limit). The client is request.client.host; behind a reverse proxy
run uvicorn with --proxy-headers so that is the real caller, not the proxy.
"""

from typing import Callable, Optional

from fastapi.responses import JSONResponse
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request

from app.domain.errors import InvalidTokenError
from app.domain.interfaces.rate_limiter import IRateLimiter
from app.presentation.api.v1.schemas.common import ErrorResponse


class RateLimitMiddleware(BaseHTTPMiddleware):
    def __init__(
        self,
        app,
        limit_per_minute: int,
        auth_limit_per_minute: int,
        auth_prefix: str,
        limiter: IRateLimiter,
        exempt_prefixes: tuple[str, ...] = (),
        identify_user: Optional[Callable[[str], str]] = None,
    ):
        super().__init__(app)
        self.limit = limit_per_minute
        self.auth_limit = auth_limit_per_minute
        self.auth_prefix = auth_prefix
        self.exempt_prefixes = exempt_prefixes
        self.limiter = limiter
        self.identify_user = identify_user

    def _client_key(self, request: Request, is_auth: bool) -> str:
        """Signed-in users are throttled one by one (many phones share one mobile-operator or Docker NAT address);
        sign-in routes and unverifiable tokens fall back to the IP."""
        header = request.headers.get("authorization", "")
        if self.identify_user and not is_auth and header[:7].lower() == "bearer ":
            try:
                return f"user:{self.identify_user(header[7:].strip())}"
            except InvalidTokenError:
                pass
        return request.client.host if request.client else "unknown"

    async def dispatch(self, request: Request, call_next):
        path = request.url.path
        if path.startswith(self.exempt_prefixes):
            return await call_next(request)

        is_auth = path.startswith(self.auth_prefix)
        client = self._client_key(request, is_auth)
        retry_after = self.limiter.check(
            f"{'auth' if is_auth else 'api'}:{client}",
            self.auth_limit if is_auth else self.limit,
        )
        if retry_after:
            return JSONResponse(
                status_code=429,
                headers={"Retry-After": str(int(retry_after) + 1)},
                content=ErrorResponse(
                    error="Too many requests", details={"retry_after_seconds": int(retry_after) + 1}, path=path
                ).model_dump(),
            )
        return await call_next(request)
