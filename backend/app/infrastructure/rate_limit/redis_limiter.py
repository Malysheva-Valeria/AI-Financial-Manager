"""Fixed one-minute window counters in Redis, shared across workers.
Falls back to the in-memory limiter if Redis fails."""
import redis
import structlog

from app.domain.interfaces.rate_limiter import IRateLimiter

logger = structlog.get_logger()

WINDOW_SECONDS = 60


class RedisRateLimiter(IRateLimiter):
    def __init__(self, client: "redis.Redis", fallback: IRateLimiter, prefix: str = "ratelimit"):
        self.client = client
        self.fallback = fallback
        self.prefix = prefix

    def check(self, key: str, limit: int) -> float:
        bucket = f"{self.prefix}:{key}"
        try:
            count = self.client.incr(bucket)
            ttl = self.client.ttl(bucket)
            if ttl < 0:  # first hit, or a counter that lost its expiry: (re)start the window
                self.client.expire(bucket, WINDOW_SECONDS)
                ttl = WINDOW_SECONDS
        except redis.RedisError as exc:
            logger.warning("rate_limit_redis_failed", error=str(exc))
            return self.fallback.check(key, limit)
        return 0.0 if count <= limit else float(ttl)
