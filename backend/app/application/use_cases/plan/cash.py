"""
Cash handling.

Monobank only sees card transactions. Cash shows up in two ways:
  * an ATM withdrawal (payment_method CASH_WITHDRAWAL) — money moves into a "cash wallet",
    it is NOT spending by itself;
  * cash purchases the user logs by hand (payment_method CASH).

Because people rarely log every coffee, un-logged cash is assumed to be spent gradually:
a withdrawal counts as spent linearly over CASH_SPEND_DAYS. Cash spending in a period is
therefore max(what the user logged, what the withdrawals imply) — diligent logging is
trusted, lazy logging is never taken as "I spent nothing".
"""
from datetime import date
from decimal import Decimal

from app.infrastructure.persistence.transaction_model import TransactionTypeEnum

CASH_SPEND_DAYS = 14
WALLET_LOOKBACK_DAYS = 60


def is_withdrawal(t) -> bool:
    return t.payment_method == "CASH_WITHDRAWAL"


def is_cash_expense(t) -> bool:
    return t.payment_method == "CASH" and t.transaction_type == TransactionTypeEnum.EXPENSE


def is_cash_income(t) -> bool:
    return t.payment_method == "CASH" and t.transaction_type == TransactionTypeEnum.INCOME


def assumed_spent(withdrawals: list, today: date) -> Decimal:
    """How much of the withdrawn cash is presumed spent by `today`."""
    total = Decimal("0")
    for w in withdrawals:
        if w.transaction_date is None:
            continue
        elapsed = max((today - w.transaction_date).days, 0)
        fraction = min(Decimal(elapsed) / CASH_SPEND_DAYS, Decimal("1"))
        total += abs(w.amount) * fraction
    return total


def period_cash_spent(transactions: list, today: date) -> dict:
    """Cash spending for a set of transactions (typically the budget period)."""
    withdrawals = [t for t in transactions if is_withdrawal(t)]
    logged = sum((abs(t.amount) for t in transactions if is_cash_expense(t)), Decimal("0"))
    assumed = assumed_spent(withdrawals, today)
    return {
        "withdrawn": sum((abs(w.amount) for w in withdrawals), Decimal("0")),
        "logged": logged,
        "assumed": assumed,
        "spent": max(logged, assumed),
    }


def wallet(transactions: list, today: date) -> dict:
    """
    Cash on hand estimated from a longer window (cash carries over between months).
    `transactions` should cover WALLET_LOOKBACK_DAYS.
    """
    withdrawals = [t for t in transactions if is_withdrawal(t)]
    cash_in = sum((abs(w.amount) for w in withdrawals), Decimal("0")) + sum(
        (abs(t.amount) for t in transactions if is_cash_income(t)), Decimal("0")
    )
    logged = sum((abs(t.amount) for t in transactions if is_cash_expense(t)), Decimal("0"))
    assumed = assumed_spent(withdrawals, today)
    spent = max(logged, assumed)
    return {
        "on_hand": max(cash_in - spent, Decimal("0")),
        "unlogged": max(assumed - logged, Decimal("0")),
    }
