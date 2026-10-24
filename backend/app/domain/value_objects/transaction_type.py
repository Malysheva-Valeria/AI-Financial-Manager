"""TransactionType value object: direction of money flow."""
from enum import Enum


class TransactionType(str, Enum):
    INCOME = "INCOME"
    EXPENSE = "EXPENSE"

    @classmethod
    def parse(cls, raw) -> "TransactionType":
        """Anything that is not INCOME is an expense."""
        return cls.INCOME if str(raw).strip().upper() == "INCOME" else cls.EXPENSE
