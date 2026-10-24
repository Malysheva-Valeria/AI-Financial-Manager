"""Everyday spending of the current period, from transactions that are already loaded (pure, no I/O)."""
from collections import defaultdict
from datetime import date
from decimal import Decimal
from typing import Optional

from app.application.use_cases.plan.cash import is_cash_expense, is_withdrawal, period_cash_spent, wallet
from app.domain.value_objects.budget_category import BudgetCategory
from app.domain.value_objects.transaction_type import TransactionType
from app.shared.helpers import fold


def flexible_spending(
    transactions: list,
    wallet_transactions: list,
    obligation_names: list[str],
    today: date,
    exclude_tx_id: Optional[int] = None,
):
    """
    Everyday spending so far. Excludes savings, payments matching an obligation name and ATM
    withdrawals (cash moves to the wallet); cash spending is estimated by use_cases.plan.cash.

    Returns (spent, top five spending lines, cash summary).
    """
    names = [n.lower() for n in obligation_names]
    txs = list(transactions)
    wallet_txs = wallet_transactions
    spent = Decimal("0")
    by_desc: dict[str, Decimal] = defaultdict(Decimal)
    counts: dict[str, int] = defaultdict(int)
    if exclude_tx_id is not None:
        txs = [t for t in txs if t.id != exclude_tx_id]
    cash_expenses: list = []
    for t in txs:
        if t.transaction_type != TransactionType.EXPENSE or is_withdrawal(t):
            continue
        if t.category == BudgetCategory.SAVINGS:
            continue
        desc = fold(t.description)
        if any(n and n in desc for n in names):
            continue
        amount = abs(t.amount)
        if is_cash_expense(t):
            cash_expenses.append(t)  # counted via the cash estimate below
            continue
        spent += amount
        key = desc or "—"
        by_desc[key] += amount
        counts[key] += 1

    cash_txs = cash_expenses + [t for t in txs if is_withdrawal(t)]
    period_cash = period_cash_spent(cash_txs, today)
    spent += period_cash["spent"]
    for t in cash_expenses:
        key = fold(t.description) or "—"
        by_desc[key] += abs(t.amount)
        counts[key] += 1
    unlogged_period = max(period_cash["assumed"] - period_cash["logged"], Decimal("0"))
    if unlogged_period > 0:
        by_desc["cash (not logged)"] += unlogged_period
        counts["cash (not logged)"] += 1

    w = wallet(wallet_txs, today)
    cash = {
        "withdrawn_this_period": float(period_cash["withdrawn"]),
        "logged_this_period": float(period_cash["logged"]),
        "unlogged_this_period": float(unlogged_period),
        "on_hand": float(w["on_hand"].quantize(Decimal("0.01"))),
    }
    top = sorted(by_desc.items(), key=lambda kv: kv[1], reverse=True)[:5]
    return spent, [
        {"description": d, "total": float(v), "count": counts[d]} for d, v in top
    ], cash

