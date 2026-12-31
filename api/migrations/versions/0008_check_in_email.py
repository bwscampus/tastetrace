"""Project: remember which accounts got the two-week check-in email.

Revision ID: 0008_check_in_email
Revises: 0007_disclaimer_acceptance

Additive and nullable, so the previous release keeps working while this
deploys. Existing accounts stay null; the sender's three-day window is what
keeps it from mailing the old ones.
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "0008_check_in_email"
down_revision: Union[str, None] = "0007_disclaimer_acceptance"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "users", sa.Column("check_in_email_sent_at", sa.DateTime(timezone=True), nullable=True)
    )


def downgrade() -> None:
    op.drop_column("users", "check_in_email_sent_at")
