"""A tiny circuit breaker: after a failure, skip the failing dependency for a while instead of waiting on it."""
import time
from typing import Callable


class CircuitBreaker:
    def __init__(self, cooldown_seconds: float = 60.0, clock: Callable[[], float] = time.monotonic):
        self.cooldown = cooldown_seconds
        self._clock = clock
        self._open_until = 0.0

    @property
    def is_open(self) -> bool:
        return self._clock() < self._open_until

    def record_failure(self) -> None:
        self._open_until = self._clock() + self.cooldown

    def record_success(self) -> None:
        self._open_until = 0.0
