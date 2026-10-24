"""Test doubles that implement the domain ports (so the tests exercise the real contracts)."""
from app.domain.interfaces.ai_service import IAIAdvisor
from app.domain.interfaces.unit_of_work import IUnitOfWork


class FakeAI(IAIAdvisor):
    """Scripted AI: returns the given plan actions and narration, no network."""

    def __init__(self, actions=None, reply=None, available=True):
        self.actions, self.reply, self._available = actions or [], reply, available

    @property
    def is_available(self) -> bool:
        return self._available

    def predict_category(self, description, amount):
        return None

    def validate_purchase(self, amount, category, budget):
        return True

    def get_financial_advice(self, question, context):
        return "advice"

    def extract_plan_actions(self, message, plan):
        return {"actions": self.actions}

    def narrate_plan(self, message, plan, applied, rejected):
        return self.reply


class NullUnitOfWork(IUnitOfWork):
    """Records commits and rollbacks instead of touching a database."""

    def __init__(self):
        super().__init__()
        self.commits = self.rollbacks = 0

    def commit(self):
        self.commits += 1

    def rollback(self):
        self.rollbacks += 1
