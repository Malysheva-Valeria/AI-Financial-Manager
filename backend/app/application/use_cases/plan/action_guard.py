"""A small model reads a question as a command ("want sneakers for 4000, what do you say?" -> an expense is logged).
Every edit the model proposes must be backed by words in the user's own message, or it is dropped.
"""
import re

_EVIDENCE: dict[str, re.Pattern] = {
    "set_income": re.compile(
        r"(?:змін|постав|зроби|оновит|встанов|change|set|update|make)\w*.*?"
        r"(?:бюджет|дохід|доход|income|budget|salary|зарплат)", re.IGNORECASE),
    "log_cash_expense": re.compile(r"готівк|налом|налич|cash", re.IGNORECASE),
    "add_obligation": re.compile(
        r"обов.?язков|платіж|платеж|комуналк|оренд|кредит|іпотек|підписк|інтернет|щомісяч|"
        r"obligation|payment|rent|utilit|loan|mortgage|subscription|internet|monthly", re.IGNORECASE),
    "add_goal": re.compile(
        r"ціль|цілі|мет[аиу]|відклас|відклад|накопич|зібрат|goal|save|saving|"
        r"(?:за|через|in)\s+\d+\s*(?:міс|дн|month|day|week|тиж)|\d{4}-\d{2}-\d{2}", re.IGNORECASE),
    "contribute_goal": re.compile(r"відклав|відклала|поклав|поклала|внесок|put aside|saved|contributed|added", re.IGNORECASE),
    "remove_obligation": re.compile(r"видал|прибер|скасу|remove|delete|cancel", re.IGNORECASE),
    "remove_goal": re.compile(r"видал|прибер|скасу|remove|delete|cancel", re.IGNORECASE),
}


def has_evidence(action: dict, message: str) -> bool:
    pattern = _EVIDENCE.get(str(action.get("type")))
    return bool(pattern and pattern.search(message))


def evidenced(actions: list[dict], message: str) -> list[dict]:
    return [a for a in actions if has_evidence(a, message)]
