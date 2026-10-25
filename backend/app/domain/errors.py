"""Domain errors."""


class DomainValidationError(ValueError):
    """A business rule was broken (e.g. a zero amount). It is a ValueError so existing handlers still catch it;
    the API turns it into HTTP 422."""


class DuplicateError(Exception):
    """A unique value (e.g. an Idempotency-Key) is already stored."""


class InvalidTokenError(Exception):
    """A token is malformed, expired, signed with another key, or of the wrong kind."""
