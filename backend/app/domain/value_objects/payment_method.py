"""PaymentMethod value object: how the money moved."""
from enum import Enum


class PaymentMethod(str, Enum):
    CARD = "CARD"
    CASH = "CASH"                        # paid or received in cash
    CASH_WITHDRAWAL = "CASH_WITHDRAWAL"  # ATM cash-out: moves to the cash wallet, not spending

    @classmethod
    def resolve(cls, explicit=None, source=None) -> "PaymentMethod":
        """An explicit method wins; the legacy source CASH_MANUAL means cash; otherwise card."""
        try:
            return cls(str(explicit or "").strip().upper())
        except ValueError:
            return cls.CASH if str(source or "").strip().upper() == "CASH_MANUAL" else cls.CARD
