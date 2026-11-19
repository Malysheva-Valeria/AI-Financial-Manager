"""sessions_and_goal_contributions

Revision ID: c9f3a7b2d5e1
Revises: b8e2f6a0c1d3
Create Date: 2026-11-13 03:00:00.000000"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op


revision: str = 'c9f3a7b2d5e1'
down_revision: Union[str, None] = 'b8e2f6a0c1d3'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column('users', sa.Column('token_version', sa.Integer(), nullable=False, server_default='0'))
    op.create_table(
        'refresh_tokens',
        sa.Column('jti', sa.String(length=64), nullable=False),
        sa.Column('user_id', sa.Integer(), nullable=False),
        sa.Column('expires_at', sa.DateTime(timezone=True), nullable=False),
        sa.Column('revoked_at', sa.DateTime(timezone=True), nullable=True),
        sa.Column('replaced_by', sa.String(length=64), nullable=True),
        sa.Column('created_at', sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(['user_id'], ['users.id'], ondelete='CASCADE'),
        sa.PrimaryKeyConstraint('jti'),
    )
    op.create_index(op.f('ix_refresh_tokens_user_id'), 'refresh_tokens', ['user_id'], unique=False)

    op.add_column('goals', sa.Column('contributed_this_period', sa.Numeric(precision=12, scale=2),
                                     nullable=False, server_default='0'))
    op.add_column('goals', sa.Column('contribution_period_start', sa.Date(), nullable=True))

    op.drop_constraint('check_amount_not_zero', 'transactions', type_='check')
    op.create_check_constraint('check_amount_positive', 'transactions', 'amount > 0')


def downgrade() -> None:
    op.drop_constraint('check_amount_positive', 'transactions', type_='check')
    op.create_check_constraint('check_amount_not_zero', 'transactions', 'amount != 0')

    op.drop_column('goals', 'contribution_period_start')
    op.drop_column('goals', 'contributed_this_period')

    op.drop_index(op.f('ix_refresh_tokens_user_id'), table_name='refresh_tokens')
    op.drop_table('refresh_tokens')
    op.drop_column('users', 'token_version')
