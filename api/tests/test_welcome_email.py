"""One welcome email per new account, and never at signup's expense."""

import pytest

from app.config import Settings, settings
from app.email import resend_client
from app.email.templates import welcome_email

NEW_USER = {"email": "new@tastetrace.test", "password": "correct horse battery"}


@pytest.fixture
def outbox(monkeypatch):
    sent: list[tuple[str, str, str]] = []

    async def fake_send_email(to, subject, html):
        sent.append((to, subject, html))

    monkeypatch.setattr("app.auth.users.send_email", fake_send_email)
    monkeypatch.setattr(settings, "WELCOME_EMAIL_ENABLED", True)
    # .test is reserved too, and the email validator refuses it by default.
    monkeypatch.setattr("email_validator.TEST_ENVIRONMENT", True)
    return sent


async def test_new_account_gets_one_welcome_email(client, outbox):
    response = await client.post("/api/auth/register", json=NEW_USER)
    assert response.status_code == 201, response.text
    assert outbox == [(NEW_USER["email"], *welcome_email())]

    # Signing in is not signing up.
    await client.post(
        "/api/auth/bearer/login",
        data={"username": NEW_USER["email"], "password": NEW_USER["password"]},
    )
    assert len(outbox) == 1


async def test_failed_signup_sends_nothing(client, outbox):
    await client.post("/api/auth/register", json=NEW_USER)
    outbox.clear()
    duplicate = await client.post("/api/auth/register", json=NEW_USER)
    assert duplicate.status_code == 400
    assert outbox == []


async def test_off_by_default(client, outbox, monkeypatch):
    assert Settings.model_fields["WELCOME_EMAIL_ENABLED"].default is False
    monkeypatch.setattr(settings, "WELCOME_EMAIL_ENABLED", False)
    response = await client.post("/api/auth/register", json=NEW_USER)
    assert response.status_code == 201
    assert outbox == []


async def test_smoke_test_addresses_are_skipped(client, outbox):
    response = await client.post(
        "/api/auth/register", json={**NEW_USER, "email": "smoke-1@example.com"}
    )
    assert response.status_code == 201
    assert outbox == []


async def test_mail_failure_does_not_break_signup(client, outbox, monkeypatch):
    async def broken(to, subject, html):
        raise RuntimeError("Resend is down")

    monkeypatch.setattr("app.auth.users.send_email", broken)
    response = await client.post("/api/auth/register", json=NEW_USER)
    assert response.status_code == 201, response.text


def test_video_line_appears_only_with_a_link(monkeypatch):
    assert "video" not in welcome_email()[1]
    monkeypatch.setattr(settings, "WELCOME_VIDEO_URL", "https://youtu.be/x?a=1&b=2")
    assert 'href="https://youtu.be/x?a=1&amp;b=2"' in welcome_email()[1]


def test_photo_logging_is_mentioned_only_when_it_works(monkeypatch):
    assert "photo" not in welcome_email()[1]
    monkeypatch.setattr(settings, "PHOTO_RECOGNITION_ENABLED", True)
    assert "Take a photo" in welcome_email()[1]


async def test_reply_to_is_sent_only_when_set(monkeypatch):
    calls = []
    monkeypatch.setattr(settings, "RESEND_API_KEY", "re_test")
    monkeypatch.setattr(
        resend_client.resend.Emails, "send", lambda params, options=None: calls.append(params)
    )
    await resend_client.send_email("a@example.com", "Hi", "<p>Hi</p>")
    monkeypatch.setattr(settings, "EMAIL_REPLY_TO", "team@example.com")
    await resend_client.send_email("a@example.com", "Hi", "<p>Hi</p>")
    assert "reply_to" not in calls[0]
    assert calls[1]["reply_to"] == "team@example.com"


PROD = {
    "ENVIRONMENT": "production",
    "SECRET_KEY": "x" * 48,
    "ALLOWED_HOSTS": "api.example.com",
    "PUBLIC_BASE_URL": "https://api.example.com",
    "PASSWORD_RESET_ENABLED": False,
    "WELCOME_EMAIL_ENABLED": True,
}


@pytest.mark.parametrize(
    "extra",
    [
        {"RESEND_API_KEY": "", "EMAIL_FROM": "hello@tastetrace.app"},
        {"RESEND_API_KEY": "re_x", "EMAIL_FROM": "onboarding@resend.dev"},
        {"RESEND_API_KEY": "re_x", "EMAIL_FROM": "TasteTrace <onboarding@resend.dev>"},
    ],
)
def test_production_refuses_a_welcome_email_that_cannot_deliver(extra):
    with pytest.raises(ValueError, match="WELCOME_EMAIL_ENABLED"):
        Settings(**PROD, **extra)


def test_production_accepts_a_real_sender():
    Settings(
        **PROD, RESEND_API_KEY="re_x", EMAIL_FROM="TasteTrace <hello@tastetrace.app>"
    )
