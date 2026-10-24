"""The two rate-limit backends behind IRateLimiter."""
import redis

from app.infrastructure.rate_limit.memory_limiter import SlidingWindowLimiter
from app.infrastructure.rate_limit.redis_limiter import RedisRateLimiter


class FakeRedis:
    """Just the commands the limiter uses, with a controllable clock."""

    def __init__(self):
        self.counts, self.expires, self.now, self.down = {}, {}, 0.0, False

    def _alive(self, key):
        if key in self.expires and self.expires[key] <= self.now:
            self.counts.pop(key, None)
            self.expires.pop(key, None)

    def incr(self, key):
        if self.down:
            raise redis.ConnectionError("down")
        self._alive(key)
        self.counts[key] = self.counts.get(key, 0) + 1
        return self.counts[key]

    def ttl(self, key):
        self._alive(key)
        if key not in self.counts:
            return -2
        return int(self.expires[key] - self.now) if key in self.expires else -1

    def expire(self, key, seconds):
        self.expires[key] = self.now + seconds


class Clock:
    now = 0.0

    def __call__(self):
        return self.now


class TestRedisRateLimiter:
    def test_counts_blocks_and_recovers(self):
        client = FakeRedis()
        limiter = RedisRateLimiter(client, fallback=SlidingWindowLimiter())
        assert [limiter.check("ip", 3) for _ in range(3)] == [0.0, 0.0, 0.0]
        wait = limiter.check("ip", 3)
        assert 0 < wait <= 60
        client.now += 61
        assert limiter.check("ip", 3) == 0.0

    def test_keys_are_independent(self):
        limiter = RedisRateLimiter(FakeRedis(), fallback=SlidingWindowLimiter())
        assert limiter.check("a", 1) == 0.0 and limiter.check("b", 1) == 0.0
        assert limiter.check("a", 1) > 0

    def test_a_counter_that_lost_its_expiry_is_given_one(self):
        client = FakeRedis()
        client.counts["ratelimit:ip"] = 5          # e.g. the process died between INCR and EXPIRE
        limiter = RedisRateLimiter(client, fallback=SlidingWindowLimiter())
        assert limiter.check("ip", 100) == 0.0
        assert client.ttl("ratelimit:ip") > 0

    def test_redis_failure_falls_back_to_the_local_counter(self):
        client = FakeRedis()
        client.down = True
        limiter = RedisRateLimiter(client, fallback=SlidingWindowLimiter(Clock()))
        assert limiter.check("ip", 1) == 0.0
        assert limiter.check("ip", 1) > 0          # still limited, not silently unlimited
