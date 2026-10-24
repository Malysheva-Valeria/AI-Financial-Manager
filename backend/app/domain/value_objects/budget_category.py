"""BudgetCategory value object: the three buckets of the 50/30/20 rule."""
from enum import Enum


class BudgetCategory(str, Enum):
    NEEDS = "NEEDS"      # 50% - essentials
    WANTS = "WANTS"      # 30% - lifestyle
    SAVINGS = "SAVINGS"  # 20% - future

    @classmethod
    def parse(cls, raw, default: "BudgetCategory | None" = None) -> "BudgetCategory":
        """Tolerant parse of user/AI input; unknown values fall back to NEEDS (or the given default)."""
        try:
            return cls(str(raw).strip().upper())
        except ValueError:
            return default or cls.NEEDS
