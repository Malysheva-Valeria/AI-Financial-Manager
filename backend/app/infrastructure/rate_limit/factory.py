import redis
import structlog

from app.core.config import settings
from app.domain.interfaces.rate_limiter import IRateLimiter
from app.infrastructure.rate_limit.memory_limiter import SlidingWindowLimiter
from app.infrastructure.rate_limit.redis_limiter import RedisRateLimiter

logger = structlog.get_logger()


def create_rate_limiter() -> IRateLimiter:
    """Redis when it is reachable (shared across workers), otherwise this process's memory."""
    local = SlidingWindowLimiter()
    try:
        client = redis.Redis(
            host=settings.redis_host, port=settings.redis_port, db=1,
            socket_connect_timeout=0.5, socket_timeout=0.5,
        )
        client.ping()
    except redis.RedisError as exc:
        logger.info("rate_limit_in_memory", reason=str(exc))
        return local
    logger.info("rate_limit_redis", host=settings.redis_host)
    return RedisRateLimiter(client, fallback=local)
