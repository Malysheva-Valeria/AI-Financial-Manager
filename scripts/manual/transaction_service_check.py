"""
Manual check of TransactionService wiring with hand-rolled mocks
(not a pytest-collected test — no assertions, just prints the result).
Run: python scripts/manual/transaction_service_check.py
"""
import asyncio
import sys
import os
import logging

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', 'backend')))

# Setup logging
logging.basicConfig(level=logging.DEBUG)

from app.application.services.transaction_service import TransactionService
from app.domain.interfaces.repositories import ITransactionRepository
from app.domain.interfaces.ai_service import IAIAdvisor
from app.domain.interfaces.notification_service import INotificationService
from app.application.services.budget_service import BudgetService

class MockRepo(ITransactionRepository):
    def add(self, transaction):
        transaction['id'] = 'mock-id'
        return transaction
    def get_by_user(self, user_id):
        return []
    def update(self, transaction):
        return transaction
    def delete(self, transaction_id):
        return True

class MockAI(IAIAdvisor):
    def predict_category(self, description, amount):
        return "Grocery"

class MockNotification(INotificationService):
    def send_push_notification(self, user_id, title, body):
        print(f"Push to {user_id}: {title} - {body}")

async def run_check():
    repo = MockRepo()
    ai = MockAI()
    budget = BudgetService()
    notification = MockNotification()

    service = TransactionService(
        transaction_repo=repo,
        ai_service=ai,
        budget_service=budget,
        notification_service=notification
    )

    data = {
        "description": "Bought some apples",
        "amount": 1500.0,
    }

    print("Testing create_transaction...")
    res = await service.create_transaction("user123", data)
    print("Result:", res)

if __name__ == "__main__":
    asyncio.run(run_check())
