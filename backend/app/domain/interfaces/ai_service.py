import abc
from typing import Optional

class IAIAdvisor(abc.ABC):
    """
    AI Advisor Interface for predicting transaction categories and generating advice.
    """

    @abc.abstractmethod
    def predict_category(self, description: str, amount: float) -> Optional[str]:
        """Predict the category of a transaction based on its description and amount."""
        raise NotImplementedError

    @abc.abstractmethod
    def validate_purchase(self, amount: float, category: str, budget: float) -> bool:
        """Validate if a purchase logic aligns with the user's budget and goals."""
        raise NotImplementedError
