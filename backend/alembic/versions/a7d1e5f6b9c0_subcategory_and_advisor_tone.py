"""subcategory_and_advisor_tone

Revision ID: a7d1e5f6b9c0
Revises: f6b9c3d4e7a8
Create Date: 2026-10-25 15:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'a7d1e5f6b9c0'
down_revision: Union[str, None] = 'f6b9c3d4e7a8'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column('transactions', sa.Column('subcategory', sa.String(length=40), nullable=True))
    op.add_column('users', sa.Column('advisor_tone', sa.String(length=20), server_default='ACCOUNTANT', nullable=False))


def downgrade() -> None:
    op.drop_column('users', 'advisor_tone')
    op.drop_column('transactions', 'subcategory')
