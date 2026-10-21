"""add_payment_method

Revision ID: c2d5e8a1b3f4
Revises: b7c1d4e2f9a0
Create Date: 2026-10-21 15:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'c2d5e8a1b3f4'
down_revision: Union[str, None] = 'b7c1d4e2f9a0'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        'transactions',
        sa.Column('payment_method', sa.String(length=20), server_default='CARD', nullable=False),
    )


def downgrade() -> None:
    op.drop_column('transactions', 'payment_method')
