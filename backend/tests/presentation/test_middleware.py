"""Rate limiting, request logging and the uniform error body."""
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.core.config import settings
from app.core.exceptions import NotFoundException
from app.domain.errors import DomainValidationError
from app.presentation.middleware.error_handler import register_exception_handlers
from app.presentation.middleware.logging_middleware import REQUEST_ID_HEADER, RequestLoggingMiddleware
from app.infrastructure.rate_limit.memory_limiter import SlidingWindowLimiter
from app.presentation.middleware.rate_limiter import RateLimitMiddleware


class FakeClock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


class TestSlidingWindowLimiter:
    def test_blocks_after_the_limit_and_recovers(self):
        clock = FakeClock()
        limiter = SlidingWindowLimiter(clock)
        assert [limiter.check("ip", 3) for _ in range(3)] == [0.0, 0.0, 0.0]
        wait = limiter.check("ip", 3)
        assert 0 < wait <= 60
        clock.now += 61
        assert limiter.check("ip", 3) == 0.0

    def test_clients_are_counted_separately(self):
        limiter = SlidingWindowLimiter(FakeClock())
        assert limiter.check("a", 1) == 0.0 and limiter.check("b", 1) == 0.0
        assert limiter.check("a", 1) > 0

    def test_idle_clients_are_swept(self):
        clock = FakeClock()
        limiter = SlidingWindowLimiter(clock)
        for i in range(999):
            limiter.check(f"ip{i}", 5)
        clock.now += 120
        limiter.check("fresh", 5)      # the 1000th call triggers the sweep
        assert list(limiter._hits) == ["fresh"]


@pytest.fixture
def client():
    app = FastAPI()
    register_exception_handlers(app)
    app.add_middleware(RequestLoggingMiddleware)
    app.add_middleware(RateLimitMiddleware, limit_per_minute=5, auth_limit_per_minute=2,
                       auth_prefix="/api/auth", exempt_prefixes=("/health", "/api/webhooks"),
                       limiter=SlidingWindowLimiter(FakeClock()))

    @app.get("/api/data")
    def data():
        return {"ok": True}

    @app.post("/api/auth/login")
    def login():
        return {"ok": True}

    @app.get("/health")
    def health():
        return {"ok": True}

    @app.get("/api/webhooks/x")
    def webhook():
        return {"ok": True}

    @app.get("/api/missing")
    def missing():
        raise NotFoundException("Nope", details={"id": 7})

    @app.get("/api/rule")
    def rule():
        raise DomainValidationError("Amount cannot be zero")

    @app.get("/api/boom")
    def boom():
        raise RuntimeError("secret internals")

    return TestClient(app, raise_server_exceptions=False)


class TestRateLimitMiddleware:
    def test_auth_endpoints_have_a_stricter_limit(self, client):
        assert [client.post("/api/auth/login").status_code for _ in range(3)] == [200, 200, 429]
        # the general bucket is unaffected
        assert client.get("/api/data").status_code == 200

    def test_429_body_and_retry_after(self, client):
        for _ in range(2):
            client.post("/api/auth/login")
        response = client.post("/api/auth/login")
        assert response.status_code == 429
        assert int(response.headers["Retry-After"]) >= 1
        assert response.json()["error"] == "Too many requests"
        assert response.json()["path"] == "/api/auth/login"

    def test_general_limit(self, client):
        codes = [client.get("/api/data").status_code for _ in range(6)]
        assert codes == [200] * 5 + [429]

    def test_health_and_webhooks_are_never_throttled(self, client):
        assert all(client.get("/health").status_code == 200 for _ in range(20))
        assert all(client.get("/api/webhooks/x").status_code == 200 for _ in range(20))


class TestRequestLogging:
    def test_request_id_is_generated_and_echoed(self, client):
        response = client.get("/api/data")
        assert len(response.headers[REQUEST_ID_HEADER]) == 32
        assert client.get("/api/data", headers={REQUEST_ID_HEADER: "abc"}).headers[REQUEST_ID_HEADER] == "abc"


class TestErrorHandler:
    def test_app_exception_body(self, client):
        response = client.get("/api/missing")
        assert response.status_code == 404
        assert response.json() == {"error": "Nope", "details": {"id": 7}, "path": "/api/missing"}

    def test_broken_business_rule_is_a_422(self, client):
        response = client.get("/api/rule")
        assert response.status_code == 422
        assert response.json() == {"error": "Amount cannot be zero", "details": {}, "path": "/api/rule"}

    def test_unexpected_errors_do_not_leak_internals(self, client, monkeypatch):
        monkeypatch.setattr(settings, "debug", False)   # debug mode deliberately includes the message
        response = client.get("/api/boom")
        assert response.status_code == 500
        assert response.json()["error"] == "Internal server error"
        assert "secret internals" not in response.text


class TestPerUserLimit:
    @staticmethod
    def _identify(token: str) -> str:
        from app.domain.errors import InvalidTokenError
        if not token.startswith("valid-"):
            raise InvalidTokenError("bad token")
        return token

    @pytest.fixture
    def shared_ip_client(self):
        app = FastAPI()
        app.add_middleware(RateLimitMiddleware, limit_per_minute=3, auth_limit_per_minute=2,
                           auth_prefix="/api/auth", limiter=SlidingWindowLimiter(FakeClock()),
                           identify_user=self._identify)

        @app.get("/api/data")
        def data():
            return {"ok": True}

        return TestClient(app)

    def test_users_behind_one_address_do_not_share_a_limit(self, shared_ip_client):
        alice = {"Authorization": "Bearer valid-alice"}
        bob = {"Authorization": "Bearer valid-bob"}
        assert [shared_ip_client.get("/api/data", headers=alice).status_code for _ in range(4)] == [200, 200, 200, 429]
        assert shared_ip_client.get("/api/data", headers=bob).status_code == 200

    def test_unverifiable_tokens_fall_back_to_the_address(self, shared_ip_client):
        """Random tokens must not buy a fresh limit each time."""
        codes = [shared_ip_client.get("/api/data", headers={"Authorization": f"Bearer junk-{i}"}).status_code
                 for i in range(4)]
        assert codes == [200, 200, 200, 429]


def test_rate_limit_counts_every_token_of_a_user_in_one_bucket():
    """Tokens carry user id + issue time: the bucket must be the user, not the token string or its claims
    (otherwise each refresh would open a fresh bucket)."""
    import time
    from app.main import rate_limit_identity
    from app.infrastructure.security.jwt_handler import JwtTokenService
    tokens = JwtTokenService()
    first = tokens.create_access_token(42)
    time.sleep(1.01)
    second = tokens.create_access_token(42)
    assert first != second
    assert rate_limit_identity(first) == rate_limit_identity(second) == "42"
