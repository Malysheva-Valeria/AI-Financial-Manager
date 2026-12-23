"""advisor_history_and_income_mode

Revision ID: b2d5f8c1e4a7
Revises: a1c4e7b9d2f3
Create Date: 2026-12-19 19:30:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'b2d5f8c1e4a7'
down_revision: Union[str, None] = 'a1c4e7b9d2f3'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        'advisor_messages',
        sa.Column('id', sa.Integer(), primary_key=True),
        sa.Column('user_id', sa.Integer(), sa.ForeignKey('users.id', ondelete='CASCADE'), nullable=False),
        sa.Column('role', sa.String(length=16), nullable=False),
        sa.Column('text', sa.Text(), nullable=False),
        sa.Column('meta', sa.JSON(), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index('ix_advisor_messages_user_id', 'advisor_messages', ['user_id'])
    op.add_column('users', sa.Column('income_mode', sa.String(length=20), nullable=False, server_default='MONTHLY'))


def downgrade() -> None:
    op.drop_column('users', 'income_mode')
    op.drop_index('ix_advisor_messages_user_id', table_name='advisor_messages')
    op.drop_table('advisor_messages')
