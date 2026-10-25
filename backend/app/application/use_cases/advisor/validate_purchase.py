from decimal import Decimal
from typing import Optional

VERDICT_OK = "OK"
VERDICT_CAUTION = "CAUTION"
VERDICT_NOT_RECOMMENDED = "NOT_RECOMMENDED"


class ValidatePurchaseUseCase:
    """
    Decides whether a planned WANTS purchase fits the user's budget.

    Pure function of the safe-to-spend snapshot (see CalculateSafeSpendUseCase) —
    deterministic and free to call, no AI involved.

    - OK:               fits inside today's daily limit
    - CAUTION:          fits the month's remaining wants budget but squeezes the days that follow
    - NOT_RECOMMENDED:  exceeds the remaining wants budget for the month
    """

    def execute(self, amount: Decimal, safe_to_spend: Optional[dict]) -> Optional[dict]:
        """Returns None when there is no active budget (safe_to_spend is None)."""
        if safe_to_spend is None:
            return None

        remaining = Decimal(str(safe_to_spend["remaining_wants"]))
        daily = Decimal(str(safe_to_spend["safe_to_spend_daily"]))
        days_left = int(safe_to_spend["days_left"])

        remaining_after = max(remaining - amount, Decimal("0"))
        daily_after = (remaining_after / days_left).quantize(Decimal("0.01"))

        if amount > remaining:
            verdict = VERDICT_NOT_RECOMMENDED
        elif amount <= daily:
            verdict = VERDICT_OK
        else:
            verdict = VERDICT_CAUTION

        return {
            "verdict": verdict,
            "amount": float(amount),
            "currency": safe_to_spend["currency"],
            "remaining_month_before": float(remaining),
            "remaining_month_after": float(remaining_after),
            "remaining_wants_before": float(remaining),
            "remaining_wants_after": float(remaining_after),
            "safe_to_spend_daily_before": float(daily),
            "safe_to_spend_daily_after": float(daily_after),
            "days_left": days_left,
        }
