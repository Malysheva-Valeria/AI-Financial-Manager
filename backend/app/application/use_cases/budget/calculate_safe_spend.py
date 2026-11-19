from typing import Callable, Optional


class CalculateSafeSpendUseCase:
    """Safe-to-spend equals the plan's daily allowance."""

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
            # Legacy field name kept for older app versions.
            "remaining_wants": plan["remaining_pool"],
        }
