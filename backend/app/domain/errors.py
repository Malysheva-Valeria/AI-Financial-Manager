"""Domain errors."""


class DomainValidationError(ValueError):
    """A business rule was broken (e.g. a zero amount). It is a ValueError so existing handlers still catch it;
    the API turns it into HTTP 422."""


class InvalidTokenError(Exception):
    """A token is malformed, expired, signed with another key, or of the wrong kind."""
