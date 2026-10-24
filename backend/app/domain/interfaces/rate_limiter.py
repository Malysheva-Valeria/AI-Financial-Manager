import abc


class IRateLimiter(abc.ABC):
    """Counts requests per key in a one-minute window."""

    @abc.abstractmethod
    def check(self, key: str, limit: int) -> float:
        """Record one request. Returns 0 if it is allowed, otherwise the seconds until it would be."""
        raise NotImplementedError
