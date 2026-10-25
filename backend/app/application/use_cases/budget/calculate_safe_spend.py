from typing import Callable, Optional


class CalculateSafeSpendUseCase:
    """
    "How much can I spend today" is the plan's daily allowance, so the dashboard,
    the plan screen and the advisor all show the same number: income minus
    obligations and goal contributions, minus what was already spent, per day left.
    """

    def __init__(self, get_plan: Callable[[int], Optional[dict]]):
        self.get_plan = get_plan

    def execute(self, user_id: int) -> Optional[dict]:
        """None if the user has no active budget."""
        plan = self.get_plan(user_id)
        if plan is None:
            return None
        return {
            "safe_to_spend_daily": plan["daily_allowance"],
            "currency": plan["currency"],
            "days_left": plan["days_left"],
            "remaining_month": plan["remaining_pool"],
            # old name, same value: kept so released app versions keep working
            "remaining_wants": plan["remaining_pool"],
        }
