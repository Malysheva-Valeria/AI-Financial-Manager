from app.application.use_cases.plan.replies import fallback_reply, money, purchase_amount

PLAN = {"currency": "UAH", "status": "OK", "remaining_pool": 24568.0, "daily_allowance": 3509.71,
        "goals": [], "cash": None, "history": None, "top_expenses": [{"description": "—", "total": 222}]}


def test_money_groups_thousands_without_decimals():
    assert money(24568.0, "UAH") == "24 568 ₴"


def test_money_keeps_kopecks_when_present():
    assert money(3509.71, "UAH") == "3\u202f509,71\u00a0₴"


def test_purchase_amount_detected_only_for_buy_questions():
    assert purchase_amount("Чи можу купити ноутбук за 30000 грн?") == 30000
    assert purchase_amount("Привіт") is None


def test_too_expensive_purchase_is_refused():
    reply = fallback_reply("Чи можу купити ноутбук за 30000 грн?", PLAN, [], [])
    assert reply.startswith("Ні")
    assert "—" not in reply.replace("—", "", 0) or "«—»" not in reply


def test_affordable_purchase_fits_daily_limit():
    assert fallback_reply("Чи можу купити каву за 180 грн?", PLAN, [], []).startswith("Так")


def test_placeholder_expense_name_is_not_quoted():
    assert "«—»" not in fallback_reply("Привіт", PLAN, [], [])


def test_buddy_tone_roasts_but_keeps_the_verdict():
    reply = fallback_reply("Чи можу купити ноутбук за 30000 грн?", {**PLAN, "tone": "BUDDY"}, [], [])
    assert "Ти серйозно" in reply and "24 568" in reply


def test_verdict_text_has_every_verdict_tone_and_language():
    from app.application.use_cases.plan.replies import verdict_text
    for v in ("OK", "CAUTION", "NOT_RECOMMENDED", "BROKE"):
        for uk in (True, False):
            for tone in ("ACCOUNTANT", "BUDDY"):
                assert verdict_text(v, 180, 1000, 100, "UAH", uk, tone)
