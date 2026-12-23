"""Plain-text replies built from the computed plan (no model involved)."""
import re

from app.application.use_cases.plan.amounts import amounts_in
from app.shared.helpers import is_cyrillic

_BUY_WORDS = ("купи", "купл", "придб", "витрат", "хочу", "хотіла", "хотів", "взяти", "взяв", "брати", "візьму",
              "buy", "purchase", "afford", "spend", "want", "get a")


def message_language(message: str) -> str:
    """"uk" unless the message is written in Latin letters only ("17000" alone is not English)."""
    return "uk" if is_cyrillic(message) or not re.search(r"[A-Za-z]", message) else "en"


def money(value: float, currency: str) -> str:
    """12345.6 -> '12 345,60 ₴'; whole sums drop the kopecks ('24 568 ₴'), like the app and /plan/ show them."""
    sign = "₴" if currency == "UAH" else currency
    text = f"{value:,.0f}" if round(value, 2) == round(value) else f"{value:,.2f}"
    return text.replace(",", "\u00a0").replace(".", ",") + f"\u00a0{sign}"


# "піца за 340", "coffee for 90": a price after "за"/"for", not a period ("за 6 місяців").
_PRICE_AFTER_ZA = re.compile(
    r"(?:^|\s)(?:за|for)\s+\d[\d\s.,]*(?:грн|₴|uah|hrn)?\s*[?!.]?\s*$", re.IGNORECASE)
# "і ще кока-колу за 100", "а ще 50 на каву", "plus 100": adds to the previous purchase question.
_FOLLOW_UP = re.compile(r"^\s*(?:(?:і|й|та|а|ну)\s+)?(?:(?:ще|також|плюс|and|also|plus)\b|\+)", re.IGNORECASE)
_EDIT_CUES = re.compile(r"готівк|cash|ціль|goal|платіж|payment|відклав|відклала|бюджет|дохід|income|budget|"
                        r"видал|прибер|remove|delete", re.IGNORECASE)


def follow_up_amount(message: str) -> float | None:
    """The amount of an "and also X for N" message that continues a purchase question, else None."""
    text = message.lower()
    if not _FOLLOW_UP.search(text) or _EDIT_CUES.search(text):
        return None
    amounts = amounts_in(text)
    return float(max(amounts)) if amounts else None


def _clause_purchase(text: str) -> float | None:
    if _PRICE_AFTER_ZA.search(text) and not _EDIT_CUES.search(text):
        amounts = amounts_in(text)
        return float(max(amounts)) if amounts else None
    if "?" not in text and not any(w in text for w in _BUY_WORDS):
        return None
    if not any(w in text for w in _BUY_WORDS) and not re.search(r"(грн|₴|uah)", text):
        return None
    amounts = amounts_in(text)   # "1,200" and "1.500" are thousands, "12,50" has kopecks
    return float(max(amounts)) if amounts else None


def purchase_amount(message: str) -> float | None:
    """The sum of a 'can I buy X for N' question, or None when the message is not one.
    "Mom gave me 500, can I buy sneakers for 400?" asks about 400: the clause with the question wins."""
    text = message.lower()
    for clause in re.split(r"[;\n]|,\s+", text):
        amount = _clause_purchase(clause)
        if amount:
            return amount
    return _clause_purchase(text)


_PHRASES = {
    # (verdict, uk, buddy) -> template; {a} amount, {r} month remainder, {d} daily limit, {w} what is bought
    ("OK", True, False): "Так, {a} вкладається в денний ліміт ({d}).",
    ("OK", True, True): "Та бери, {a} — це навіть не боляче, денний ліміт {d}.",
    ("OK", False, False): "Yes, {a} fits today's limit ({d}).",
    ("OK", False, True): "Go on, {a} won't hurt — today's limit is {d}.",
    ("CAUTION", True, False): "Можна, але {a} більше за денний ліміт ({d}) — наступні дні доведеться заощаджувати.",
    ("CAUTION", True, True): "Ну можна, але {a} — це більше за твій денний ліміт ({d}). Потім будеш їсти макарони.",
    ("CAUTION", False, False): "You can, but {a} is above today's limit ({d}) — the next days will be tighter.",
    ("CAUTION", False, True): "Fine, but {a} is over your daily limit ({d}). Pasta week incoming.",
    ("NOT_RECOMMENDED", True, False):
        "Ні, {a} більше, ніж лишилось на місяць після обов'язкових платежів і цілей ({r}).",
    ("NOT_RECOMMENDED", True, True):
        "Ти серйозно? {a}, коли на місяць лишилось {r}? Ні, сьогодні ми цього не купуємо.",
    ("NOT_RECOMMENDED", False, False):
        "No: {a} is more than what is left this month after obligations and goals ({r}).",
    ("NOT_RECOMMENDED", False, True): "Are you serious? {a} when only {r} is left this month? Not buying that today.",
    ("BROKE", True, False): "Зараз краще утриматися від покупок: бюджет на місяць вичерпано.",
    ("BROKE", True, True): "Бюджет на місяць уже в нулі. Жодних покупок, друже.",
    ("BROKE", False, False): "Better hold off on purchases now: this month's budget is used up.",
    ("BROKE", False, True): "This month's budget is already at zero. No shopping, buddy.",
}


def verdict_text(verdict: str, amount: float, remaining: float, daily: float, cur: str,
                 uk: bool = True, tone: str = "ACCOUNTANT") -> str:
    """One sentence for a purchase verdict, in the user's chosen tone (no model involved)."""
    template = _PHRASES[(verdict, uk, tone == "BUDDY")]
    return template.format(a=money(amount, cur), r=money(remaining, cur), d=money(daily, cur))


def _purchase_verdict(amount: float, plan: dict, uk: bool, tone: str = "ACCOUNTANT") -> str:
    cur = plan["currency"]
    remaining, daily = plan["remaining_pool"], plan["daily_allowance"]
    if plan["status"] in ("OBLIGATIONS_EXCEED_INCOME", "OVERSPENT", "WAITING_FOR_INCOME"):
        verdict = "BROKE"
    elif amount > remaining:
        verdict = "NOT_RECOMMENDED"
    elif amount <= daily:
        verdict = "OK"
    else:
        verdict = "CAUTION"
    return verdict_text(verdict, amount, remaining, daily, cur, uk, tone)


def _label(action: dict, cur: str, uk: bool) -> str:
    if action.get("type") == "log_income":
        return (f"надходження {money(action['amount'], cur)}" if uk
                else f"income of {money(action['amount'], cur)}")
    if action.get("type") == "set_income":
        return (f"місячний дохід тепер {money(action['amount'], cur)}" if uk
                else f"monthly income is now {money(action['amount'], cur)}")
    return action.get("name") or action.get("type", "")


_HINT_UK = ("Не зрозуміла, що змінити. Я вмію: змінити місячний дохід (\"змінити бюджет на 17000\"), "
            "додати платіж чи ціль, записати витрату готівкою і сказати, чи можна купити щось.")
_HINT_EN = ("I did not catch what to change. I can: change the monthly income (\"set budget to 17000\"), "
            "add a payment or a goal, log a cash expense and tell whether a purchase fits.")


def fallback_reply(message: str, plan: dict, applied: list[dict], rejected: list[dict], hint: bool = True) -> str:
    """Deterministic reply written from the computed plan, used when the model is unavailable or silent."""
    uk = message_language(message) == "uk"
    cur = plan["currency"]
    parts: list[str] = []
    purchase = plan["purchase"] if "purchase" in plan else (
        {"amount": a} if (a := purchase_amount(message)) else None)
    amount = purchase["amount"] if purchase else None
    verdict = _purchase_verdict(amount, plan, uk, plan.get("tone", "ACCOUNTANT")) if amount else None
    if verdict and purchase.get("previous") is not None:
        parts.append(f"Разом з попереднім: {money(amount, cur)}." if uk else f"Together with the previous one: {money(amount, cur)}.")
    if verdict:
        parts.append(verdict)
    if hint and not verdict and not applied and not rejected:
        parts.append(_HINT_UK if uk else _HINT_EN)
    if applied:
        parts.append(("Записав зміни: " if uk else "Saved: ") +
                     ", ".join(_label(a, cur, uk) for a in applied) + ".")
    if rejected:
        parts.append("Не вдалося застосувати частину змін." if uk
                     else "Some changes could not be applied.")

    if plan["status"] == "WAITING_FOR_INCOME":
        parts.append("Цього місяця грошей ще не надходило. Напишіть, коли щось отримаєте, наприклад «батьки дали 500»."
                     if uk else "No money has come in this month yet. Tell me when it does, e.g. \"got 500 from mom\".")
    elif plan["status"] == "OBLIGATIONS_EXCEED_INCOME" and plan.get("income_mode") == "IRREGULAR":
        parts.append("Поки що отримано менше, ніж потрібно на обов'язкові платежі." if uk
                     else "So far less has come in than your fixed payments need.")
    elif plan["status"] == "OBLIGATIONS_EXCEED_INCOME":
        parts.append("Обов'язкові платежі перевищують дохід — їх треба переглянути." if uk
                     else "Your fixed obligations exceed your income — they need a review.")
    elif verdict:
        pass
    elif plan["status"] == "OVERSPENT":
        parts.append(f"Ви вже перевитратили місячний ліміт на {money(abs(plan['remaining_pool']), cur)}." if uk
                     else f"You have overspent this month's pool by {money(abs(plan['remaining_pool']), cur)}.")
    else:
        parts.append(f"Можна витрачати близько {money(plan['daily_allowance'], cur)} на день." if uk
                     else f"You can spend about {money(plan['daily_allowance'], cur)} per day.")
        rhythm = plan.get("income_rhythm")
        if plan.get("income_mode") == "IRREGULAR" and rhythm and not rhythm["overdue"]:
            parts.append(f"Наступні гроші орієнтовно {rhythm['next_expected']} (зазвичай ~{money(rhythm['typical_amount'], cur)})."
                         if uk else
                         f"Next money is expected around {rhythm['next_expected']} (usually ~{money(rhythm['typical_amount'], cur)}).")

    for g in plan["goals"]:
        if g["remaining"] <= 0:
            continue
        if uk:
            s = f"«{g['name']}»: відкладайте {money(g['monthly_contribution'], cur)}/міс"
            if not g["feasible"] and g["achievable_by"]:
                s += f" — на цей темп ціль буде досягнута до {g['achievable_by']}"
        else:
            s = f"'{g['name']}': set aside {money(g['monthly_contribution'], cur)}/month"
            if not g["feasible"] and g["achievable_by"]:
                s += f" — at this pace the goal is reached by {g['achievable_by']}"
        parts.append(s + ".")
        fc = g.get("forecast") or {}
        if fc.get("realistic_date"):
            parts.append((f"За вашим реальним темпом накопичень (за даними банку) це буде близько {fc['realistic_date']}."
                          if uk else
                          f"At your actual saving pace (from your bank data) that would be around {fc['realistic_date']}."))
        elif plan.get("history"):
            parts.append("Зараз ви витрачаєте більше, ніж заробляєте, тож накопичити не вдається — потрібно скоротити витрати."
                         if uk else
                         "You currently spend more than you earn, so saving isn't happening yet — expenses need to come down.")
    cash = plan.get("cash") or {}
    if cash.get("unlogged_this_period", 0) > 0:
        parts.append((f"Ви зняли готівку, але записали лише частину витрат: ще ~{money(cash['unlogged_this_period'], cur)} "
                      "вважаю витраченими. Розкажіть, на що пішла готівка." if uk else
                      f"You withdrew cash but logged only part of it: ~{money(cash['unlogged_this_period'], cur)} "
                      "is assumed spent. Tell me what the cash went on."))
    top = [t for t in plan["top_expenses"] if (t.get("description") or "").strip("—- ")]
    if top and not verdict:
        t = top[0]
        parts.append((f"Найбільше йде на «{t['description']}» ({money(t['total'], cur)}) — тут найлегше заощадити."
                      if uk else
                      f"Most of your spending goes to '{t['description']}' ({money(t['total'], cur)}) — easiest place to cut."))
    return " ".join(parts)
