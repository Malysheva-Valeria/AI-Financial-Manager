import os

# The API throttles per client IP; the suite hammers the same endpoints from one test client.
# Rate limiting has its own tests (tests/presentation/test_middleware.py) with an explicit limiter.
os.environ.setdefault("RATE_LIMIT_ENABLED", "false")

# The suite must not depend on the developer's local .env (environment variables win over it): registration open,
# no public address (so no real call to the bank's webhook API), no local model.
os.environ["REGISTRATION_ENABLED"] = "true"
os.environ["PUBLIC_BASE_URL"] = ""
os.environ["AI_PROVIDER"] = "none"
