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
    ({"type": "log_cash_expense"}, "купив на ринку за 250 готівкою"),
    ({"type": "set_income"}, "змінити бюджет на 17000"),
    ({"type": "add_obligation"}, "додай платіж інтернет 300"),
    ({"type": "add_goal"}, "хочу відкласти 30000 на відпустку"),
    ({"type": "contribute_goal"}, "відклав 2000 на відпустку"),
    ({"type": "remove_goal"}, "видали ціль відпустка"),
])
def test_actions_the_user_really_asked_for_are_kept(action, message):
    assert has_evidence(action, message)


def test_evidenced_keeps_only_the_backed_ones():
    actions = [{"type": "log_cash_expense"}, {"type": "set_income", "amount": 17000}]
    assert evidenced(actions, "змінити бюджет на 17000") == [{"type": "set_income", "amount": 17000}]


def test_a_plain_goal_with_a_deadline_is_kept_but_a_priced_wish_is_not():
    assert has_evidence({"type": "add_goal"}, "відпустка 30000 за 5 місяців")
    assert not has_evidence({"type": "add_goal"}, "хочу кросівки за 4000 грн")
