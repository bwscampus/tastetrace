"""The two-week email: once per account, on time, and never to old accounts."""

import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import select
from sqlalchemy.ext.asyncio import async_sessionmaker

from app.auth.models import User
from app.config import Settings, settings
from app.email import check_in
from app.email.check_in import send_due_check_ins
from app.main import create_app

NOW = datetime(2027, 1, 20, 12, tzinfo=UTC)


@pytest.fixture
def sessions(engine):
    return async_sessionmaker(engine, expire_on_commit=False)


@pytest.fixture
def outbox(monkeypatch):
    sent: list[tuple[str, str | None]] = []

    async def fake_send_email(to, subject, html, *, idempotency_key=None):
        sent.append((to, idempotency_key))

    monkeypatch.setattr(check_in, "send_email", fake_send_email)
    monkeypatch.setattr(check_in, "PAUSE_SECONDS", 0)
    return sent


async def add_user(sessions, email: str, age: timedelta, **extra) -> User:
    async with sessions() as session:
        user = User(email=email, hashed_password="x", created_at=NOW - age, **extra)
        session.add(user)
        await session.commit()
        return user


async def test_sent_once_at_two_weeks(sessions, outbox):
    user = await add_user(sessions, "a@tastetrace.app", timedelta(days=14, minutes=5))
    assert await send_due_check_ins(sessions, NOW) == 1
    assert await send_due_check_ins(sessions, NOW + timedelta(hours=1)) == 0
    assert outbox == [("a@tastetrace.app", f"check-in/{user.id}")]


async def test_who_does_not_get_it(sessions, outbox):
    await add_user(sessions, "new@tastetrace.app", timedelta(days=13, hours=23))
    await add_user(sessions, "old@tastetrace.app", timedelta(days=18))
    await add_user(sessions, "off@tastetrace.app", timedelta(days=15), is_active=False)
    await add_user(sessions, "smoke-1@example.com", timedelta(days=15))
    assert await send_due_check_ins(sessions, NOW) == 0
    assert outbox == []


async def test_a_failure_is_retried_and_does_not_stop_the_others(
    sessions, outbox, monkeypatch
):
    await add_user(sessions, "first@tastetrace.app", timedelta(days=15))
    await add_user(sessions, "second@tastetrace.app", timedelta(days=14, hours=1))
    working = check_in.send_email

    async def flaky(to, subject, html, *, idempotency_key=None):
        if to.startswith("first"):
            raise RuntimeError("Resend is down")
        await working(to, subject, html, idempotency_key=idempotency_key)

    monkeypatch.setattr(check_in, "send_email", flaky)
    assert await send_due_check_ins(sessions, NOW) == 1
    monkeypatch.setattr(check_in, "send_email", working)
    assert await send_due_check_ins(sessions, NOW + timedelta(hours=1)) == 1
    assert [to for to, _ in outbox] == ["second@tastetrace.app", "first@tastetrace.app"]


async def test_an_account_claimed_elsewhere_is_left_alone(sessions, outbox, monkeypatch):
    """Two instances overlap during a deploy; only one may send."""
    await add_user(sessions, "a@tastetrace.app", timedelta(days=15))
    await add_user(sessions, "b@tastetrace.app", timedelta(days=14, hours=1))
    record = check_in.send_email

    async def other_instance_gets_b(to, subject, html, *, idempotency_key=None):
        await record(to, subject, html, idempotency_key=idempotency_key)
        async with sessions() as session:
            b = await session.scalar(select(User).where(User.email == "b@tastetrace.app"))
            b.check_in_email_sent_at = NOW
            await session.commit()

    monkeypatch.setattr(check_in, "send_email", other_instance_gets_b)
    assert await send_due_check_ins(sessions, NOW) == 1
    assert [to for to, _ in outbox] == ["a@tastetrace.app"]


@pytest.mark.parametrize("enabled", [True, False])
async def test_the_loop_runs_only_when_enabled(monkeypatch, enabled):
    started = asyncio.Event()

    async def fake_loop(_):
        started.set()
        await asyncio.Event().wait()

    monkeypatch.setattr("app.main.run_check_in_loop", fake_loop)
    config = settings.model_copy(update={"CHECK_IN_EMAIL_ENABLED": enabled})
    app = create_app(config)
    async with app.router.lifespan_context(app):
        await asyncio.sleep(0)
        assert started.is_set() is enabled


def test_off_by_default_and_needs_a_real_sender():
    assert Settings.model_fields["CHECK_IN_EMAIL_ENABLED"].default is False
    with pytest.raises(ValueError, match="CHECK_IN_EMAIL_ENABLED"):
        Settings(
            ENVIRONMENT="production",
            SECRET_KEY="x" * 48,
            ALLOWED_HOSTS="api.example.com",
            PUBLIC_BASE_URL="https://api.example.com",
            PASSWORD_RESET_ENABLED=False,
            CHECK_IN_EMAIL_ENABLED=True,
            RESEND_API_KEY="",
        )
