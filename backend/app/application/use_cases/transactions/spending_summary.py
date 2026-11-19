from datetime import date
from decimal import Decimal

from app.domain.interfaces.repositories import ITransactionRepository
from app.domain.value_objects.budget_category import BudgetCategory
from app.domain.value_objects.payment_method import PaymentMethod
from app.domain.value_objects.transaction_type import TransactionType


class SpendingSummaryUseCase:
    """Aggregates a user's transactions over [start, end] for stats screens/charts."""

    def __init__(self, transaction_repo: ITransactionRepository):
        self.transaction_repo = transaction_repo

    def execute(self, user_id: int, start: date, end: date, currency: str = "UAH") -> dict:
        """Only transactions in `currency` are added up (amounts in different currencies cannot be summed)."""
        income = Decimal("0")
        expense = Decimal("0")
        by_category = {c: Decimal("0") for c in BudgetCategory}
        by_day: dict[date, Decimal] = {}

        for t in self.transaction_repo.get_by_user_between(user_id, start, end):
            if t.currency != currency:
                continue
            if t.payment_method == PaymentMethod.CASH_WITHDRAWAL:   # cash moves to the wallet: not spending by itself (as in the plan)
                continue
            amount = abs(t.amount)
            if t.transaction_type == TransactionType.INCOME:
                income += amount
                continue
            expense += amount
            by_category[t.category] += amount
            by_day[t.transaction_date] = by_day.get(t.transaction_date, Decimal("0")) + amount

        return {
            "start_date": start.isoformat(),
            "currency": currency,
            "end_date": end.isoformat(),
            "total_income": float(income),
            "total_expense": float(expense),
            "net": float(income - expense),
            "expense_by_category": {c.value: float(v) for c, v in by_category.items()},
            "daily_expenses": [
                {"date": d.isoformat(), "amount": float(v)} for d, v in sorted(by_day.items())
            ],
        }
