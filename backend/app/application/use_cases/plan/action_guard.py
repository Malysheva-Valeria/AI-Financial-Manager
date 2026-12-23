"""Validate model-proposed plan edits against the user's own message.
Amounts and names must appear in the message, otherwise the edit is dropped."""
import re
from difflib import SequenceMatcher

from app.application.use_cases.plan.amounts import NUMBER, amount_spans, amounts_in, same_amount
from app.shared.helpers import fold

_EVIDENCE: dict[str, re.Pattern] = {
    "set_income": re.compile(
        r"(?:змін|постав|зроби|оновит|встанов|change|set|update|make|мій|моя|my)\w*.*?"
        r"(?:бюджет|дохід|доход|income|budget|salary|зарплат)", re.IGNORECASE),
    "log_cash_expense": re.compile(r"готівк|налом|налич|cash", re.IGNORECASE),
    "log_income": re.compile(r"дали|дав|дала|отрима|прийшл|прийшов|заробив|заробила|перекину|скину|подарува|"
                             r"got|received|earned|gave", re.IGNORECASE),
    "add_obligation": re.compile(
        r"обов.?язков|платіж|платеж|комуналк|оренд|кредит|іпотек|підписк|інтернет|щоміся[чц]|"
        r"obligation|payment|rent|utilit|loan|mortgage|subscription|internet|monthly", re.IGNORECASE),
    "add_goal": re.compile(
        r"ціль|цілі|мет[аиу]|відклас|відклад|накопич|зібрат|goal|save|saving|"
        r"(?:за|через|in)\s+\d+\s*(?:міс|дн|month|day|week|тиж)|\d{4}-\d{2}-\d{2}", re.IGNORECASE),
    "contribute_goal": re.compile(r"відклав|відклала|поклав|поклала|внесок|put aside|saved|contributed|added", re.IGNORECASE),
    "remove_obligation": re.compile(r"видал|прибер|скасу|remove|delete|cancel", re.IGNORECASE),
    "remove_goal": re.compile(r"видал|прибер|скасу|remove|delete|cancel", re.IGNORECASE),
}

# Which fields carry money, and which carry the name of the thing edited.
_AMOUNT_FIELDS = {
    "set_income": ("amount",),
    "log_cash_expense": ("amount",),
    "log_income": ("amount",),
    "add_obligation": ("amount",),
    "add_goal": ("target_amount", "saved_amount"),
    "contribute_goal": ("amount",),
}
_NAMED = ("add_obligation", "add_goal", "contribute_goal", "remove_obligation", "remove_goal")

# income keyword followed by an amount
_INCOME_AMOUNT = re.compile(
    r"(?:бюджет|дох[оі]д|зарплат|income|budget|salary)\w*(?P<tail>[^\d]{0,30}(?:" + NUMBER + r")"
    # optional "from X to Y" form; Y is the new value
    r"(?:[^\d]{0,8}?(?<![^\W\d_])(?:на|до|to)\s+(?:" + NUMBER + r"))?)",
    re.IGNORECASE,
)
_MIN_STEM = 3


_WORD = re.compile(r"[^\W\d_]+(?:['’ʼ][^\W\d_]+)*")   # apostrophes stay inside a word
_CYRILLIC = re.compile(r"[а-яіїєґё]")
# Case endings of Ukrainian (and Russian) nouns and adjectives, longest first; and the English plural.
_ENDINGS = sorted({
    "ами", "ями", "ові", "еві", "єві", "ого", "ому", "ими", "іми", "ою", "ею", "єю", "ям", "ях", "ам", "ах", "ом",
    "ем", "єм", "ів", "їв", "ей", "ий", "ій", "ої", "им", "ім", "их", "іх", "ая", "яя", "ую", "юю", "а", "я", "у",
    "ю", "і", "и", "ї", "е", "є", "о", "ь", "й", "s",
}, key=len, reverse=True)
# consonant alternation in Ukrainian case forms
_ALTERNATION = {"ц": "к", "з": "г", "с": "х"}
# generic words that do not identify an item
_GENERIC = {
    "ціль", "мета", "підписк", "платіж", "платеж", "обовязков", "щомісячн", "goal", "subscription", "payment",
    "monthly", "bill",
}
_TRANSLIT = str.maketrans({
    "а": "a", "б": "b", "в": "v", "г": "g", "ґ": "g", "д": "d", "е": "e", "є": "ie", "ж": "zh", "з": "z", "и": "y",
    "і": "i", "ї": "i", "й": "i", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s",
    "т": "t", "у": "u", "ф": "f", "х": "kh", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "shch", "ь": "", "ю": "iu",
    "я": "ia", "ё": "e", "ы": "y", "э": "e", "ъ": "",
})


def _root(word: str) -> str:
    """The word without its case ending (at least 3 letters stay)."""
    for ending in _ENDINGS:
        if word.endswith(ending) and len(word) - len(ending) >= _MIN_STEM:
            word = word[: -len(ending)]
            break
    return word[:-1] + _ALTERNATION.get(word[-1], word[-1]) if word else word


def _sound(word: str) -> str:
    """Rough Latin transliteration to compare brands across alphabets."""
    latin = word.translate(_TRANSLIT)
    for a, b in (("ph", "f"), ("ck", "k"), ("x", "ks"), ("w", "v"), ("q", "k"), ("c", "k"), ("y", "i"), ("j", "i")):
        latin = latin.replace(a, b)
    return re.sub(r"(.)\1+", r"\1", latin)


def _same_word(name_word: str, message_word: str) -> bool:
    """Same word up to its case ending, or a close transliteration."""
    if bool(_CYRILLIC.search(name_word)) == bool(_CYRILLIC.search(message_word)):
        return _root(name_word) == _root(message_word)
    a, b = _sound(_root(name_word)), _sound(_root(message_word))
    return len(a) >= 4 and len(b) >= 4 and a[0] == b[0] and SequenceMatcher(None, a, b).ratio() >= 0.8


def _plain(word: str) -> str:
    return re.sub(r"['’ʼ]", "", word)


def _words(text) -> list[str]:
    return [_plain(w) for w in _WORD.findall(fold(text))]


def _mentions(name, message: str) -> list[tuple[str, int, int]]:
    """(word of the name, start, end in the message) for every meaningful word of the name the message contains."""
    found = []
    for m in _WORD.finditer(fold(message)):
        for w in _words(name):
            if len(w) >= _MIN_STEM and _same_word(w, _plain(m.group(0))):
                found.append((w, m.start(), m.end()))
    return found


def _mention_spans(name, message: str) -> list[tuple[int, int]]:
    return [(start, end) for _, start, end in _mentions(name, message)]


def name_mentioned(name, message: str) -> bool:
    """A meaningful word of `name` (3+ letters) is a word of the message (up to its case ending)."""
    return bool(_mentions(name, message))


def _specific(name) -> list[str]:
    """Meaningful words of a name (3+ letters, generic words skipped)."""
    words = [w for w in _words(name) if len(w) >= _MIN_STEM]
    return [w for w in words if not any(w.startswith(g) for g in _GENERIC)] or words


def _roots(name) -> frozenset[str]:
    return frozenset(_root(w) for w in _specific(name))


def _times(words: list[str], message: str) -> int:
    """How many times the message has all of `words` (the rarest one decides)."""
    said = [_plain(w) for w in _WORD.findall(fold(message))]
    return min((sum(1 for m in said if _same_word(w, m)) for w in words), default=0)


def item_named(target, items, message: str):
    """The item the message names in full, or None if ambiguous."""
    own = _roots(target.name)
    longer = [i for i in items if i is not target and own < _roots(i.name) and target_mentioned(i.name, message)]
    if not longer:
        return target
    widest = [i for i in longer if not any(_roots(i.name) < _roots(j.name) for j in longer)]
    # Mentions of the target's words that are not part of a longer name: the target named on its own.
    alone = _times(_specific(target.name), message) - sum(
        _times([w for w in _specific(i.name) if _root(w) not in own], message) for i in widest)
    if alone > 0:
        return target
    return widest[0] if len(widest) == 1 else None


def target_mentioned(name, message: str) -> bool:
    """True if every meaningful word of the name is in the message."""
    specific = _specific(name)
    if not specific:
        return bool(fold(name)) and fold(name) in _words(message)   # a short name ("TV") must be written as is
    found = {w for w, _, _ in _mentions(name, message)}
    return all(w in found for w in specific)


def _amounts_backed(action: dict, message: str) -> bool:
    written = amounts_in(message)
    for field in _AMOUNT_FIELDS.get(str(action.get("type")), ()):
        value = action.get(field)
        if field == "saved_amount" and not value:
            continue   # an optional field left empty
        if value is None or not same_amount(value, written):
            return False
    return True


def _income_backed(action: dict, message: str) -> bool:
    return any(same_amount(action.get("amount"), amounts_in(m.group("tail"))) for m in _INCOME_AMOUNT.finditer(message))


def has_evidence(action: dict, message: str) -> bool:
    kind = str(action.get("type"))
    pattern = _EVIDENCE.get(kind)
    if not (pattern and pattern.search(message)):
        return False
    if not _amounts_backed(action, message):
        return False
    if kind in _NAMED and not name_mentioned(action.get("name"), message):
        return False
    if kind == "set_income" and not _income_backed(action, message):
        return False
    return True


def _amounts_near_their_names(actions: list[dict], message: str) -> list[dict]:
    """Each amount must sit next to its own item name, in a consistent order."""
    priced = [a for a in actions if a.get("type") in _NAMED and a.get("type") in _AMOUNT_FIELDS]
    first: dict[int, tuple[int, int]] = {}
    for a in priced:
        spots = _mention_spans(a.get("name"), message)
        if spots:
            first[id(a)] = min(spots)
    placed = sorted((a for a in priced if id(a) in first), key=lambda a: first[id(a)])
    if len(placed) < 2 or len({first[id(a)] for a in placed}) < len(placed):
        return actions
    spans = amount_spans(fold(message))

    def inside(action: dict, lo: int, hi: int) -> bool:
        for field in _AMOUNT_FIELDS[action["type"]]:
            value = action.get(field)
            if field == "saved_amount" and not value:
                continue
            if not any(lo <= at < hi and same_amount(value, [amount]) for amount, at in spans):
                return False
        return True

    starts = [first[id(a)][0] for a in placed]
    ends = [first[id(a)][1] for a in placed]
    after_name = all(inside(a, starts[i], starts[i + 1] if i + 1 < len(placed) else 1 << 30)
                     for i, a in enumerate(placed))
    before_name = all(inside(a, ends[i - 1] if i else 0, ends[i]) for i, a in enumerate(placed))
    if after_name or before_name:
        return actions
    return [a for a in actions if a not in placed]


def evidenced(actions: list[dict], message: str) -> list[dict]:
    return _amounts_near_their_names([a for a in actions if has_evidence(a, message)], message)
