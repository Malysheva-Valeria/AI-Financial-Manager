import os

# The API throttles per client IP; the suite hammers the same endpoints from one test client.
# Rate limiting has its own tests (tests/presentation/test_middleware.py) with an explicit limiter.
os.environ.setdefault("RATE_LIMIT_ENABLED", "false")
