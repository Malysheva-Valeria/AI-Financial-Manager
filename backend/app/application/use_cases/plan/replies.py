"""Plain-text replies built from the computed plan (no model involved)."""
from app.shared.helpers import is_cyrillic


def fallback_reply(message: str, plan: dict, applied: list[dict], rejected: list[dict]) -> str:
    """Deterministic reply written from the computed plan, used when the model is unavailable or silent."""
    uk = is_cyrillic(message)
    cur = plan["currency"]
    parts: list[str] = []
    if applied:
        parts.append(("Записав зміни: " if uk else "Saved: ") +
                     ", ".join(a["name"] for a in applied) + ".")
    if rejected:
        parts.append("Не вдалося застосувати частину змін." if uk
                     else "Some changes could not be applied.")

    if plan["status"] == "OBLIGATIONS_EXCEED_INCOME":
        parts.append("Обов'язкові платежі перевищують дохід — їх треба переглянути." if uk
                     else "Your fixed obligations exceed your income — they need a review.")
    elif plan["status"] == "OVERSPENT":
        parts.append(f"Ви вже перевитратили місячний ліміт на {abs(plan['remaining_pool']):.0f} {cur}." if uk
                     else f"You have overspent this month's pool by {abs(plan['remaining_pool']):.0f} {cur}.")
    else:
        parts.append(f"Можна витрачати близько {plan['daily_allowance']:.0f} {cur} на день." if uk
                     else f"You can spend about {plan['daily_allowance']:.0f} {cur} per day.")

    for g in plan["goals"]:
        if g["remaining"] <= 0:
            continue
        if uk:
            s = f"«{g['name']}»: відкладайте {g['monthly_contribution']:.0f} {cur}/міс"
            if not g["feasible"] and g["achievable_by"]:
                s += f" — на цей темп ціль буде досягнута до {g['achievable_by']}"
        else:
            s = f"'{g['name']}': set aside {g['monthly_contribution']:.0f} {cur}/month"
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
        parts.append((f"Ви зняли готівку, але записали лише частину витрат: ще ~{cash['unlogged_this_period']:.0f} {cur} "
                      "вважаю витраченими. Розкажіть, на що пішла готівка." if uk else
                      f"You withdrew cash but logged only part of it: ~{cash['unlogged_this_period']:.0f} {cur} "
                      "is assumed spent. Tell me what the cash went on."))
    if plan["top_expenses"]:
        t = plan["top_expenses"][0]
        parts.append((f"Найбільше йде на «{t['description']}» ({t['total']:.0f} {cur}) — тут найлегше заощадити."
                      if uk else
                      f"Most of your spending goes to '{t['description']}' ({t['total']:.0f} {cur}) — easiest place to cut."))
    return " ".join(parts)
