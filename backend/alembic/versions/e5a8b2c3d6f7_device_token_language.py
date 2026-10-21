"""device_token_language

Revision ID: e5a8b2c3d6f7
Revises: d4e7f1a9c2b5
Create Date: 2026-10-21 18:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'e5a8b2c3d6f7'
down_revision: Union[str, None] = 'd4e7f1a9c2b5'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column('device_tokens', sa.Column('language', sa.String(length=2), server_default='uk', nullable=False))


def downgrade() -> None:
    op.drop_column('device_tokens', 'language')
