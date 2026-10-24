import abc
from typing import Optional


class IAIAdvisor(abc.ABC):
    """
    AI port: categorisation, advice, and the conversational budget plan.

    The AI never computes money: it only classifies, extracts structured edits
    from a message, and narrates facts that were computed deterministically.
    """

    @property
    def is_available(self) -> bool:
        """False when no model is configured; callers then use their rule-based fallbacks."""
        return True

    @abc.abstractmethod
    def predict_category(self, description: str, amount: float) -> Optional[str]:
        """Predict the category of a transaction based on its description and amount."""
        raise NotImplementedError

    @abc.abstractmethod
    def validate_purchase(self, amount: float, category: str, budget: float) -> bool:
        """Validate if a purchase logic aligns with the user's budget and goals."""
        raise NotImplementedError

    @abc.abstractmethod
    def get_financial_advice(self, question: str, context: Optional[dict]) -> str:
        """Answer a free-form money question given the user's safe-to-spend snapshot."""
        raise NotImplementedError

    @abc.abstractmethod
    def extract_plan_actions(self, message: str, plan: dict) -> dict:
        """Turn a chat message into plan edits: {"actions": [{"type": ..., ...}]}."""
        raise NotImplementedError

    @abc.abstractmethod
    def narrate_plan(self, message: str, plan: dict, applied: list, rejected: list) -> Optional[str]:
        """Explain the computed plan in the user's language; None if nothing could be written."""
        raise NotImplementedError
