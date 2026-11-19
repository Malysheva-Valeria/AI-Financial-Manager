"""Small pure helpers used by several layers (no I/O, no framework)."""
import re
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

_timezone = ZoneInfo("Europe/Kyiv")


def set_timezone(name: str) -> None:
    """The calendar the app's dates ("today", days left) follow; set once at startup."""
    global _timezone
    _timezone = ZoneInfo(name)


def today() -> date:
    """Today in the app's timezone. The server runs in UTC, so date.today() is
    yesterday for users between midnight and 02:00-03:00 local time."""
    return datetime.now(_timezone).date()


def local_date(unix_seconds: int | float) -> date:
    """The calendar day of a moment in the app's timezone (a bank time of 00:30 in Kyiv is that day, not
    the previous one as in UTC)."""
    return datetime.fromtimestamp(unix_seconds, tz=_timezone).date()


_CYRILLIC = re.compile(r"[а-яіїєґА-ЯІЇЄҐ]")


def fold(text) -> str:
    """Trim and lower-case for comparisons; None becomes ''."""
    return str(text or "").strip().lower()


def clip(text, limit: int) -> str:
    """Trim and cut to at most `limit` characters (a column or display limit)."""
    return str(text or "").strip()[:limit]


def is_cyrillic(text) -> bool:
    """True if the text has Cyrillic letters, so replies match the user's language."""
    return bool(_CYRILLIC.search(str(text or "")))


_SECRET_PATH = re.compile(r"(/webhooks/[^/]+/)[^/]+")


def mask_path(path: str) -> str:
    """The Monobank webhook URL carries a secret hash: never write it to logs."""
    return _SECRET_PATH.sub(r"\1***", path)


def shift_months(day: date, months: int) -> date:
    """The first day of the month `months` away from `day`'s month (negative goes back)."""
    index = day.year * 12 + (day.month - 1) + months
    return date(index // 12, index % 12 + 1, 1)


def last_day_of_previous_month(day: date) -> date:
    return day.replace(day=1) - timedelta(days=1)
