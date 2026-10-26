"""
Offline fallback for the plan chat: a deliberately conservative phrase parser used only
when no AI is available (AI_PROVIDER=none, or the local model is down). It recognises a few unambiguous patterns in
Ukrainian/English and returns the same action dicts the AI extractor produces; anything
unclear yields no action (the user can always use the Plan screen). A message with several
intents ("rent 8000 and save 15000 for a trip") is split into clauses that are read one by one.
"""
import re
from datetime import date, timedelta
from typing import Optional
from app.shared.helpers import today as local_today

_AMOUNT = re.compile(r"(\d[\d\s]*(?:[.,]\d{1,2})?)\s*(?:грн|uah|₴|гривень|гривні)?", re.IGNORECASE)

_OBLIGATION_WORDS = (
    "обов'язков", "обовʼязков", "обов’язков", "комуналк", "оренд", "кредит", "іпотек", "підписк", "інтернет",
    "obligation", "rent", "utilities", "loan", "mortgage", "subscription", "internet", "bill",
)
_GOAL_WORDS = ("ціль", "цілі", "накопич", "відкласти на", "goal", "save for", "saving for")
_SAVE_FOR = re.compile(
    r"(?:відкласти|відкладати|накопичити|накопичувати|save|set aside)\s+"
    r"(?P<amount>\d[\d\s]*(?:[.,]\d{1,2})?)\s*(?:грн|uah|₴)?\s+(?:на|for)\s+(?P<name>.+)",
    re.IGNORECASE,
)
_CLAUSE_SPLIT = re.compile(r"\s*(?:;|\n|,\s|\s(?:і|та|а ще|ще|and|also)\s)\s*", re.IGNORECASE)
_INCOME_CHANGE = re.compile(
    r"(?:змін|постав|зроби|оновит|встанов|change|set|update|make)\w*.*?"
    r"(?:місячн\w*\s+(?:бюджет|дохід|доход)|бюджет|дохід|monthly\s+(?:budget|income)|income|budget)",
    re.IGNORECASE,
)
_TARGET_AMOUNT = re.compile(r"(?:на|до|to|=)\s*(\d[\d\s]*(?:[.,]\d{1,2})?)", re.IGNORECASE)
_CASH_WORDS = ("готівк", "cash")
_SPEND_WORDS = ("витрат", "купив", "купила", "заплатив", "заплатила", "записав", "записала", "віддав", "віддала",
                "spent", "paid", "bought", "logged")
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
    text = re.sub(r"(?:за|in|через)\s+\d{1,4}\s*(?:міс\w*|months?|дн\w*|days?)|(?:до|by)?\s*\d{4}-\d{2}-\d{2}", " ",
                  text, flags=re.IGNORECASE)
    text = _AMOUNT.sub(" ", text)
    for w in drop:
        text = re.sub(w + r"\w*", " ", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(додай|додати|add|a|an|the|на|for|per|в|у|місяць|month|щомісяця|грн|uah|до|by|за|мені|я|та|і|bill|payment)\b", " ", text,
                  flags=re.IGNORECASE)
    return " ".join(text.replace("'", "").split()).strip(" .,:;-")[:100]


def _deadline(text: str, today: date) -> Optional[str]:
    m = re.search(r"(\d{4}-\d{2}-\d{2})", text)
    if m:
        return m.group(1)
    m = re.search(r"(?:за|in|через)\s+(\d{1,2})\s*(?:міс|month)", text, re.IGNORECASE)
    if m:
        return (today + timedelta(days=int(int(m.group(1)) * 30.44))).isoformat()
    m = re.search(r"(?:за|in|через)\s+(\d{1,4})\s*(?:дн|day)", text, re.IGNORECASE)
    if m:
        return (today + timedelta(days=int(m.group(1)))).isoformat()
    return None


def parse_message(message: str, goal_names: list[str], today: Optional[date] = None) -> list[dict]:
    today = today or local_today()
    income = _parse_income_change(message)
    if income:
        return [income]
    clauses = [c for c in _CLAUSE_SPLIT.split(message) if c and re.search(r"\d", c)]
    actions: list[dict] = []
    for clause in clauses:
        actions += _parse_clause(clause, goal_names, today)
    return actions[:5]


def _parse_income_change(message: str) -> Optional[dict]:
    """"змінити суму місячного бюджету з 10 000 на 17 000" -> set_income 17000 (the number after на/to, else the last)."""
    if not _INCOME_CHANGE.search(message):
        return None
    targets = _TARGET_AMOUNT.findall(message)
    raw = targets[-1] if targets else None
    if raw is None:
        numbers = _AMOUNT.findall(message)
        raw = numbers[-1] if numbers else None
    if raw is None:
        return None
    try:
        amount = float(re.sub(r"\s", "", raw).replace(",", "."))
    except ValueError:
        return None
    return {"type": "set_income", "amount": amount} if amount > 0 else None


def _parse_clause(message: str, goal_names: list[str], today: date) -> list[dict]:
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

    # New goal from a sentence: "хочу відкласти 15000 на відпустку за 150 днів"
    saving = _SAVE_FOR.search(low)
    if saving:
        name = _clean_name(saving.group("name"), ())
        target = _number(saving.group("amount"))
        if name and target:
            return [{"type": "add_goal", "name": name.capitalize(), "target_amount": target,
                     "deadline": _deadline(low, today)}]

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
