"""Push alert rules: fire only when one action crosses a threshold."""
from typing import Optional

SPEND_WARN = 0.8
SPEND_LIMIT = 1.0
GOAL_HALF = 0.5
GOAL_DONE = 1.0

_TEXT = {
    "uk": {
        "limit": ("Ліміт на місяць вичерпано", "Ви витратили весь бюджет на щоденні витрати ({spent:.0f} з {pool:.0f} {cur})."),
        "warn": ("Використано 80% бюджету", "Витрачено {spent:.0f} з {pool:.0f} {cur}. До кінця місяця — {days} дн."),
        "goal_half": ("Ціль «{name}»: вже половина!", "Накопичено {saved:.0f} з {target:.0f} {cur}."),
        "goal_done": ("Ціль «{name}» досягнута 🎉", "Ви накопичили {target:.0f} {cur}."),
        "large": ("Велика витрата", "Ви витратили {amount:.0f} {cur}: «{description}»."),
    },
    "en": {
        "limit": ("Monthly limit used up", "You've spent your whole everyday budget ({spent:.0f} of {pool:.0f} {cur})."),
        "warn": ("80% of your budget used", "Spent {spent:.0f} of {pool:.0f} {cur}. {days} days left this month."),
        "goal_half": ("Goal '{name}': halfway there!", "Saved {saved:.0f} of {target:.0f} {cur}."),
        "goal_done": ("Goal '{name}' reached 🎉", "You saved {target:.0f} {cur}."),
        "large": ("Large expense", "You spent {amount:.0f} {cur}: \"{description}\"."),
    },
}


def _usage(plan: dict) -> Optional[float]:
    pool = plan["daily_pool"]
    return plan["spent_flexible"] / pool if pool > 0 else None


def spending_alert(before: dict, after: dict, lang: str = "uk") -> Optional[tuple[str, str]]:
    """The most severe spending threshold crossed between two plan snapshots, if any."""
    b, a = _usage(before), _usage(after)
    if b is None or a is None:
        return None
    kind = "limit" if b < SPEND_LIMIT <= a else "warn" if b < SPEND_WARN <= a else None
    if kind is None:
        return None
    title, body = _TEXT[lang][kind]
    fmt = dict(spent=after["spent_flexible"], pool=after["daily_pool"], cur=after["currency"],
               days=after["days_left"])
    return title.format(**fmt), body.format(**fmt)


LARGE_EXPENSE = 1000.0


def large_expense_alert(transaction, lang: str = "uk") -> Optional[tuple[str, str]]:
    """An expense (never income or a transfer in) above LARGE_EXPENSE."""
    if getattr(transaction.transaction_type, "value", transaction.transaction_type) != "EXPENSE":
        return None
    amount = float(abs(transaction.amount))
    if amount <= LARGE_EXPENSE:
        return None
    title, body = _TEXT[lang]["large"]
    fmt = dict(amount=amount, cur=transaction.currency, description=(transaction.description or "—")[:60])
    return title.format(**fmt), body.format(**fmt)


def goal_alert(goal_before: dict, goal_after: dict, currency: str, lang: str = "uk") -> Optional[tuple[str, str]]:
    b, a = goal_before["progress"], goal_after["progress"]
    kind = "goal_done" if b < GOAL_DONE <= a else "goal_half" if b < GOAL_HALF <= a else None
    if kind is None:
        return None
    title, body = _TEXT[lang][kind]
    fmt = dict(name=goal_after["name"], saved=goal_after["saved_amount"], target=goal_after["target_amount"],
               cur=currency)
    return title.format(**fmt), body.format(**fmt)
