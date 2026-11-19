"""Domain errors."""


class DomainValidationError(ValueError):
    """Broken business rule; mapped to HTTP 422."""


class DuplicateError(Exception):
    """A unique value (e.g. an Idempotency-Key) is already stored."""


class InvalidTokenError(Exception):
    """A token is malformed, expired, signed with another key, or of the wrong kind."""


class ConflictError(Exception):
    """The request conflicts with stored data (e.g. a budget period that overlaps another one): HTTP 409.
    The message is meant for the client."""
