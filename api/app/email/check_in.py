"""The two-week check-in email.

An hourly loop inside the API process rather than a separate cron service: one
query an hour does not justify a second deployable. Two copies running at once
(a deploy overlapping the old instance, a second replica) are safe, because an
account is claimed in the database before anything is sent to it.
"""

import asyncio
import logging
from datetime import UTC, datetime, timedelta

from sqlalchemy import or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.auth.models import User
from app.email.resend_client import UNDELIVERABLE_DOMAINS, send_email
from app.email.templates import check_in_email

logger = logging.getLogger("app.email")

SEND_AFTER = timedelta(days=14)
# How late the email may be. It bounds retries, and it means switching the
# feature on does not mail every older account "you're two weeks in".
GRACE = timedelta(days=3)
INTERVAL_SECONDS = 60 * 60
BATCH = 200
# Resend allows a couple of requests a second.
PAUSE_SECONDS = 0.6


async def send_due_check_ins(
    session_maker: async_sessionmaker[AsyncSession],
    now: datetime | None = None,
) -> int:
    """Email every account that has just turned two weeks old, once each."""
    now = now or datetime.now(UTC)
    due = (
        select(User.id, User.email)
        .where(
            User.check_in_email_sent_at.is_(None),
            User.is_active.is_(True),
            User.created_at <= now - SEND_AFTER,
            User.created_at > now - SEND_AFTER - GRACE,
            ~or_(*(User.email.ilike(f"%@{d}") for d in sorted(UNDELIVERABLE_DOMAINS))),
        )
        .order_by(User.created_at)
        .limit(BATCH)
    )
    async with session_maker() as session:
        accounts = (await session.execute(due)).all()

    subject, html = check_in_email()
    sent = 0
    for user_id, email in accounts:
        async with session_maker() as session:
            claimed = await session.execute(
                update(User)
                .where(User.id == user_id, User.check_in_email_sent_at.is_(None))
                .values(check_in_email_sent_at=now)
            )
            await session.commit()
        if claimed.rowcount != 1:
            continue  # another instance has it, or the account was deleted
        try:
            await send_email(
                email, subject, html, idempotency_key=f"check-in/{user_id}"
            )
            sent += 1
        except Exception:
            logger.exception("Failed to send check-in email for %s", user_id)
            async with session_maker() as session:
                # Give it back, so the next hourly run tries again.
                await session.execute(
                    update(User)
                    .where(User.id == user_id)
                    .values(check_in_email_sent_at=None)
                )
                await session.commit()
        await asyncio.sleep(PAUSE_SECONDS)
    return sent


async def run_check_in_loop(
    session_maker: async_sessionmaker[AsyncSession],
) -> None:
    while True:
        try:
            await send_due_check_ins(session_maker)
        except Exception:
            # A database blip must not end the loop until the next deploy.
            logger.exception("Check-in email run failed")
        await asyncio.sleep(INTERVAL_SECONDS)
