"""Sliding window kept in this process's memory: dependency-free, exact, but per process."""
import time
from collections import defaultdict, deque
from threading import Lock
from typing import Callable

from app.domain.interfaces.rate_limiter import IRateLimiter

WINDOW_SECONDS = 60.0
_SWEEP_EVERY = 1000  # drop idle clients so the table cannot grow without bound


class SlidingWindowLimiter(IRateLimiter):
    def __init__(self, clock: Callable[[], float] = time.monotonic):
        self._clock = clock
        self._hits: dict[str, deque[float]] = defaultdict(deque)
        self._lock = Lock()
        self._calls = 0

    def check(self, key: str, limit: int) -> float:
        now = self._clock()
        with self._lock:
            self._calls += 1
            if self._calls % _SWEEP_EVERY == 0:
                self._sweep(now)
            hits = self._hits[key]
            while hits and now - hits[0] >= WINDOW_SECONDS:
                hits.popleft()
            if len(hits) >= limit:
                return max(WINDOW_SECONDS - (now - hits[0]), 0.1)
            hits.append(now)
            return 0.0

    def _sweep(self, now: float) -> None:
        for key in [k for k, h in self._hits.items() if not h or now - h[-1] >= WINDOW_SECONDS]:
            del self._hits[key]
