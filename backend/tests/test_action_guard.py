import pytest

from app.application.use_cases.plan.action_guard import evidenced, has_evidence


@pytest.mark.parametrize("action, message", [
    ({"type": "log_cash_expense"}, "хочу кросівки за 4000 грн, шо скажеш"),
    ({"type": "log_cash_expense"}, "а якщо пивка за 150 грн взяти?"),
    ({"type": "add_goal"}, "як змінити місячний бюджет"),
    ({"type": "set_income"}, "скільки я можу витрачати на день"),
    ({"type": "add_obligation"}, "чи можу я купити телефон за 15000"),
    ({"type": "unknown"}, "змінити бюджет на 17000"),
])
def test_actions_without_words_to_back_them_are_dropped(action, message):
    assert not has_evidence(action, message)


@pytest.mark.parametrize("action, message", [
    ({"type": "log_cash_expense", "description": "ринок", "amount": 250}, "купив на ринку за 250 готівкою"),
    ({"type": "set_income", "amount": 17000}, "змінити бюджет на 17000"),
    ({"type": "add_obligation", "name": "Інтернет", "amount": 300}, "додай платіж інтернет 300"),
    ({"type": "add_goal", "name": "Відпустка", "target_amount": 30000}, "хочу відкласти 30000 на відпустку"),
    ({"type": "contribute_goal", "name": "Відпустка", "amount": 2000}, "відклав 2000 на відпустку"),
    ({"type": "remove_goal", "name": "Відпустка"}, "видали ціль відпустка"),
])
def test_actions_the_user_really_asked_for_are_kept(action, message):
    assert has_evidence(action, message)


def test_evidenced_keeps_only_the_backed_ones():
    actions = [{"type": "log_cash_expense"}, {"type": "set_income", "amount": 17000}]
    assert evidenced(actions, "змінити бюджет на 17000") == [{"type": "set_income", "amount": 17000}]


def test_a_plain_goal_with_a_deadline_is_kept_but_a_priced_wish_is_not():
    assert has_evidence({"type": "add_goal", "name": "Відпустка", "target_amount": 30000}, "відпустка 30000 за 5 місяців")
    assert not has_evidence({"type": "add_goal", "name": "Кросівки", "target_amount": 4000}, "хочу кросівки за 4000 грн")


# Edits must match the message, not only its kind

def test_inflated_income_and_unrelated_goal_removal_are_dropped():
    """Only the Netflix removal is backed by the message."""
    message = "видали підписку Netflix і зміни дохід на 35000"
    proposed = [
        {"type": "remove_obligation", "name": "Netflix"},
        {"type": "remove_goal", "name": "а"},
        {"type": "set_income", "amount": 3500000},
    ]
    assert evidenced(proposed, message) == [{"type": "remove_obligation", "name": "Netflix"}]
    assert has_evidence({"type": "set_income", "amount": 35000}, message)


@pytest.mark.parametrize("amount, message", [
    (35000, "зміни дохід на 35 000"),
    (35000, "зміни дохід на 35к"),
    (40000, "мій дохід тепер 40 тис"),
    (17000, "змінити суму місячного бюджету з 10 000грн, на 17 000грн"),
    (1200, "set income to 1,200"),
])
def test_income_amount_may_be_written_in_any_usual_way(amount, message):
    assert has_evidence({"type": "set_income", "amount": amount}, message)


@pytest.mark.parametrize("message", [
    "Встанови ціль машина 200000 за 24 місяці",
    "Постав ціль відпустка 30000, бюджет дозволяє",
    "зроби нагадування: оренда 8000, бо бюджет малий",
])
def test_the_word_budget_next_to_another_number_is_not_an_income_change(message):
    numbers = [200000, 30000, 8000]
    assert not any(has_evidence({"type": "set_income", "amount": n}, message) for n in numbers)


def test_an_amount_the_user_did_not_write_is_dropped_for_every_kind():
    assert not has_evidence({"type": "add_obligation", "name": "Інтернет", "amount": 3000}, "додай платіж інтернет 300")
    assert not has_evidence({"type": "contribute_goal", "name": "Відпустка", "amount": 20000},
                            "відклав 2000 на відпустку")
    assert not has_evidence({"type": "log_cash_expense", "description": "кава", "amount": 1500},
                            "записав готівкою 150 на каву")


def test_a_removal_must_name_something_the_user_mentioned():
    assert not has_evidence({"type": "remove_goal", "name": "Машина"}, "видали ціль відпустка")
    assert has_evidence({"type": "remove_goal", "name": "Відпустка"}, "видали відпустку")


def test_a_one_letter_name_never_matches_a_goal():
    from app.application.services.plan_chat_service import PlanChatService

    class Item:
        def __init__(self, name):
            self.name = name

    goals = [Item("Машина"), Item("Відпустка")]
    assert PlanChatService._find(goals, "а") is None
    assert PlanChatService._find(goals, "машина").name == "Машина"
    assert PlanChatService._find(goals, "відпуст").name == "Відпустка"
