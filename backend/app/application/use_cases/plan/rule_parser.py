"""
Offline fallback for the plan chat: a deliberately conservative phrase parser used only
when no AI is available (no Gemini key). It recognises a few unambiguous patterns in
Ukrainian/English and returns the same action dicts the AI extractor produces; anything
unclear yields no action (the user can always use the Plan screen).
"""
import re
from datetime import date, timedelta
from typing import Optional

_AMOUNT = re.compile(r"(\d[\d\s]*(?:[.,]\d{1,2})?)\s*(?:грн|uah|₴|гривень|гривні)?", re.IGNORECASE)

_OBLIGATION_WORDS = (
    "обов'язков", "обовʼязков", "обов’язков", "комуналк", "оренд", "кредит", "іпотек", "підписк", "інтернет",
    "obligation", "rent", "utilities", "loan", "mortgage", "subscription", "internet",
)
_GOAL_WORDS = ("ціль", "цілі", "накопич", "відкласти на", "goal", "save for", "saving for")
_CASH_WORDS = ("готівк", "cash")
_SPEND_WORDS = ("витрат", "купив", "купила", "заплатив", "заплатила", "spent", "paid", "bought")
_NEEDS_WORDS = ("продукт", "ринок", "ринк", "аптек", "проїзд", "groceries", "market", "pharmacy", "transport")


def _number(text: str) -> Optional[float]:
    best = None
    for m in _AMOUNT.finditer(text):
        raw = re.sub(r"\s", "", m.group(1)).replace(",", ".")
        try:
            value = float(raw)
        except ValueError:
            continue
        if value > 0 and (best is None or value > best):
            best = value
    return best


def _clean_name(text: str, drop: tuple[str, ...]) -> str:
    text = re.sub(r"(?:за|in|через)\s+\d{1,2}\s*(?:міс\w*|months?)|(?:до|by)?\s*\d{4}-\d{2}-\d{2}", " ", text,
                  flags=re.IGNORECASE)
    text = _AMOUNT.sub(" ", text)
    for w in drop:
        text = re.sub(w + r"\w*", " ", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(додай|додати|add|на|for|per|в|у|місяць|month|щомісяця|грн|uah|до|by|за|мені|я|та|і)\b", " ", text,
                  flags=re.IGNORECASE)
    return " ".join(text.replace("'", "").split()).strip(" .,:;-")[:100]


def _deadline(text: str, today: date) -> Optional[str]:
    m = re.search(r"(\d{4}-\d{2}-\d{2})", text)
    if m:
        return m.group(1)
    m = re.search(r"(?:за|in|через)\s+(\d{1,2})\s*(?:міс|month)", text, re.IGNORECASE)
    if m:
        return (today + timedelta(days=int(int(m.group(1)) * 30.44))).isoformat()
    return None


def parse_message(message: str, goal_names: list[str], today: Optional[date] = None) -> list[dict]:
    today = today or date.today()
    low = message.lower()
    amount = _number(low)
    if amount is None:
        return []

    has = lambda words: any(w in low for w in words)  # noqa: E731

    # Cash purchase: "купив на ринку за 250 готівкою"
    if has(_CASH_WORDS) and has(_SPEND_WORDS):
        desc = _clean_name(low, _CASH_WORDS + _SPEND_WORDS) or "Cash"
        return [{"type": "log_cash_expense", "description": desc, "amount": amount,
                 "category": "NEEDS" if has(_NEEDS_WORDS) else "WANTS"}]

    # Money put toward an existing goal: "відклав 2000 на відпустку"
    if has(("відклав", "поклав", "put aside", "saved ", "contributed")):
        for name in goal_names:
            # compare on a stem so Ukrainian case endings match ("відпустка" ~ "відпустку")
            if name.lower()[: max(len(name) - 1, 4)] in low:
                return [{"type": "contribute_goal", "name": name, "amount": amount}]

    # New goal: "ціль відпустка 30000 за 5 місяців"
    if has(_GOAL_WORDS):
        name = _clean_name(low, _GOAL_WORDS)
        if name:
            return [{"type": "add_goal", "name": name.capitalize(), "target_amount": amount,
                     "deadline": _deadline(low, today)}]

    # Fixed obligation: "додай платіж інтернет 300", "оренда 10000"
    if has(_OBLIGATION_WORDS) or "платіж" in low or "payment" in low:
        name = _clean_name(low, ("платіж", "payment") + tuple(w for w in ("обов'язков", "обовʼязков", "обов’язков", "obligation")))
        if name:
            return [{"type": "add_obligation", "name": name.capitalize(), "amount": amount}]
    return []
