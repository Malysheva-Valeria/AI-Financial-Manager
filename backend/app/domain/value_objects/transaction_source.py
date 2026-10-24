"""TransactionSource value object: where a transaction came from."""
from enum import Enum


class TransactionSource(str, Enum):
    MANUAL = "MANUAL"
    MONOBANK = "MONOBANK"

    @classmethod
    def parse(cls, raw) -> "TransactionSource":
        """Accepts the legacy client values CASH_MANUAL (typed in) and CARD_AUTO (bank feed)."""
        value = str(raw).strip().upper()
        if value in ("MONOBANK", "CARD_AUTO"):
            return cls.MONOBANK
        return cls.MANUAL
