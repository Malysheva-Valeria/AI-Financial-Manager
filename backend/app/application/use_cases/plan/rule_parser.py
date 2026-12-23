"""Offline rule-based parser for the plan chat, used when no model is available.
Recognises unambiguous patterns only; unclear messages yield no action."""
import re
from datetime import date, timedelta
from typing import Optional

from app.application.use_cases.plan.amounts import NUMBER, amounts_in, to_amount
from app.shared.helpers import today as local_today

_AMOUNT = re.compile(NUMBER + r"\s*(?:грн|uah|₴|гривень|гривні)?", re.IGNORECASE)
_CURRENCY_WORD = r"(?:\s*(?:грн|uah|₴|гривень|гривні|hrn)\.?)?"

_OBLIGATION_WORDS = (
    "обов'язков", "обовʼязков", "обов’язков", "комуналк", "оренд", "кредит", "іпотек", "підписк", "інтернет",
    "obligation", "rent", "utilities", "loan", "mortgage", "subscription", "internet", "bill",
)
_GOAL_WORDS = ("ціль", "цілі", "накопич", "відкласти на", "goal", "save for", "saving for")
_SAVE_FOR = re.compile(
    r"(?:відкласти|відкладати|накопичити|накопичувати|save|set aside)\s+"
    r"(?P<amount>" + NUMBER + r")\s*(?:грн|uah|₴)?\s+(?:на|for)\s+(?P<name>.+)",
    re.IGNORECASE,
)
_CLAUSE_SPLIT = re.compile(r"\s*(?:;|\n|,\s|\s(?:і|та|а ще|ще|and|also)\s)\s*", re.IGNORECASE)
# Income changes need an explicit command followed by the amount.
_INCOME_KEYWORD = r"(?:(?:місячн\w*|monthly)\s+)?(?:бюджет\w*|дох[оі]д\w*|зарплат\w*|income|budget|salary)"
_INCOME_CHANGE = re.compile(
    r"(?:(?:змін\w*|постав\w*|встанов\w*|онов\w*|зроби\w*|change|set|update|make)\s+(?:[^\W\d]+\s+){0,3}?"
    + _INCOME_KEYWORD + r"|(?:мій|моя|my)\s+" + _INCOME_KEYWORD + r")"
    r"\s*(?:(?:з|from)\s+(?:" + NUMBER + r")" + _CURRENCY_WORD + r"[\s,]*)?"
    r"(?:на|до|to|=|:|—|-|is|тепер|становить|now)?\s*(?P<amount>" + NUMBER + r")",
    re.IGNORECASE,
)
_CASH_WORDS = ("готівк", "cash")
_SPEND_WORDS = ("витрат", "купив", "купила", "заплатив", "заплатила", "записав", "записала", "віддав", "віддала",
                "spent", "paid", "bought", "logged")
# "батьки дали 500", "отримала 500 стипендії", "прийшло 500", "got 500 from mom"
_INCOME_RECEIVED = re.compile(
    r"\b(?:дали|дав|дала|подарува\w*|отрима\w*|отримав|прийшл\w*|прийшов|заробив|заробила|перекину\w*|скину\w*|"
    r"got|received|earned|was given|gave me)\b", re.IGNORECASE)
_INCOME_NOT = re.compile(r"\b(?:чи|можу|купи\w*|витрат\w*|заплати\w*|віддав|віддала|позичи\w*|борг\w*|"
                         r"can i|buy|spend|paid|owe)\b|\?", re.IGNORECASE)
_NEEDS_WORDS = ("продукт", "ринок", "ринк", "аптек", "проїзд", "groceries", "market", "pharmacy", "transport")


def _number(text: str) -> Optional[float]:
    """Largest amount in the text."""
    values = [v for v in amounts_in(text) if v > 0]
    return float(max(values)) if values else None


def _clean_name(text: str, drop: tuple[str, ...]) -> str:
    text = re.sub(r"(?:за|in|через)\s+\d{1,4}\s*(?:міс\w*|months?|дн\w*|days?)|(?:до|by)?\s*\d{4}-\d{2}-\d{2}", " ",
                  text, flags=re.IGNORECASE)
    text = _AMOUNT.sub(" ", text)
    for w in drop:
        text = re.sub(w + r"\w*", " ", text, flags=re.IGNORECASE)
    # strip command verbs and calendar words from names
    text = re.sub(r"\b(?:встанов|постав|зроб|змін|онов|створ|запиш|нагадуванн)\w*|\b(?:числа|числі|рази|разів)\b",
                  " ", text, flags=re.IGNORECASE)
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
    """Explicit income change command, ignored when the message is about something else."""
    low = message.lower()
    if any(w in low for w in _GOAL_WORDS + _OBLIGATION_WORDS + _CASH_WORDS) or "платіж" in low:
        return None
    m = _INCOME_CHANGE.search(message)
    if not m:
        return None
    amount = to_amount(m.group("amount"))
    return {"type": "set_income", "amount": float(amount)} if amount and amount > 0 else None


def _parse_clause(message: str, goal_names: list[str], today: date) -> list[dict]:
    low = message.lower()
    amount = _number(low)
    if amount is None:
        return []

    has = lambda words: any(w in low for w in words)  # noqa: E731

    # Money received
    if _INCOME_RECEIVED.search(low) and not _INCOME_NOT.search(low):
        desc = _clean_name(low, ("дали", "дав", "дала", "отрима", "прийшл", "прийшов", "заробив", "заробила",
                                 "перекину", "скину", "подарува", "got", "received", "earned", "gave", "from",
                                 "від", "мені", "me")) or "Income"
        return [{"type": "log_income", "description": desc.capitalize(), "amount": amount,
                 "cash": has(_CASH_WORDS)}]

    # Cash purchase
    if has(_CASH_WORDS) and has(_SPEND_WORDS):
        desc = _clean_name(low, _CASH_WORDS + _SPEND_WORDS) or "Cash"
        return [{"type": "log_cash_expense", "description": desc, "amount": amount,
                 "category": "NEEDS" if has(_NEEDS_WORDS) else "WANTS"}]

    # Contribution to an existing goal
    if has(("відклав", "відклал", "поклав", "поклал", "put aside", "saved ", "contributed")):
        for name in goal_names:
            # stem match to tolerate case endings
            if name.lower()[: max(len(name) - 1, 4)] in low:
                return [{"type": "contribute_goal", "name": name, "amount": amount}]

    # New goal from a savings sentence
    saving = _SAVE_FOR.search(low)
    if saving:
        name = _clean_name(saving.group("name"), ())
        target = _number(saving.group("amount"))
        if name and target:
            return [{"type": "add_goal", "name": name.capitalize(), "target_amount": target,
                     "deadline": _deadline(low, today)}]

    # New goal
    if has(_GOAL_WORDS):
        name = _clean_name(low, _GOAL_WORDS)
        if name:
            return [{"type": "add_goal", "name": name.capitalize(), "target_amount": amount,
                     "deadline": _deadline(low, today)}]

    # Fixed obligation
    if has(_OBLIGATION_WORDS) or "платіж" in low or "payment" in low:
        name = _clean_name(low, ("платіж", "payment") + tuple(w for w in ("обов'язков", "обовʼязков", "обов’язков", "obligation")))
        if name:
            return [{"type": "add_obligation", "name": name.capitalize(), "amount": amount}]
    return []
