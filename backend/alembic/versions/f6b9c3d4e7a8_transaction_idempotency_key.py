"""transaction_idempotency_key

Revision ID: f6b9c3d4e7a8
Revises: e5a8b2c3d6f7
Create Date: 2026-10-25 12:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'f6b9c3d4e7a8'
down_revision: Union[str, None] = 'e5a8b2c3d6f7'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column('transactions', sa.Column('idempotency_key', sa.String(length=64), nullable=True))
    op.create_unique_constraint('uq_transaction_idempotency', 'transactions', ['user_id', 'idempotency_key'])


def downgrade() -> None:
    op.drop_constraint('uq_transaction_idempotency', 'transactions', type_='unique')
    op.drop_column('transactions', 'idempotency_key')
