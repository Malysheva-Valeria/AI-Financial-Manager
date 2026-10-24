"""Structured logging setup (structlog): readable in development, JSON in production."""
import logging

import structlog

# A log field whose NAME contains one of these is never written with its value.
SENSITIVE_FIELDS = ("password", "token", "secret", "authorization", "cookie", "api_key", "encryption_key", "hash")
REDACTED = "***"


def redact_sensitive(_logger, _method, event_dict: dict) -> dict:
    for key in list(event_dict):
        if key != "event" and any(word in key.lower() for word in SENSITIVE_FIELDS):
            event_dict[key] = REDACTED
    return event_dict


def configure_logging(debug: bool = False) -> None:
    processors = [
        structlog.contextvars.merge_contextvars,  # request_id etc. bound by the logging middleware
        redact_sensitive,
        structlog.processors.add_log_level,
        structlog.processors.TimeStamper(fmt="iso", utc=True),
    ]
    if debug:
        processors.append(structlog.dev.ConsoleRenderer())
    else:
        processors += [structlog.processors.format_exc_info, structlog.processors.JSONRenderer()]

    structlog.configure(
        processors=processors,
        wrapper_class=structlog.make_filtering_bound_logger(logging.DEBUG if debug else logging.INFO),
        cache_logger_on_first_use=True,
    )
