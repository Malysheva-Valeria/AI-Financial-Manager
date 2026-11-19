"""transaction_amounts_positive

Revision ID: b8e2f6a0c1d3
Revises: a7d1e5f6b9c0
Create Date: 2026-10-26 12:00:00.000000"""
from typing import Sequence, Union

from alembic import op


revision: str = 'b8e2f6a0c1d3'
down_revision: Union[str, None] = 'a7d1e5f6b9c0'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.execute("UPDATE transactions SET amount = abs(amount) WHERE amount < 0")


def downgrade() -> None:
    # Only bank imports were negative; manual rows were positive and stay so.
    op.execute("UPDATE transactions SET amount = -abs(amount) "
               "WHERE transaction_type = 'EXPENSE' AND mono_transaction_id IS NOT NULL")
