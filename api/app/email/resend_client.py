"""Transactional email via Resend.

Resend only delivers to arbitrary inboxes from a domain you have verified. The
default `onboarding@resend.dev` sender delivers ONLY to the email address that
owns the Resend account — fine for your own testing, useless for real users.
Verify a domain and set EMAIL_FROM before asking anyone else to reset a
password.
"""

import asyncio
import logging

import resend

from app.config import settings

logger = logging.getLogger("app.email")


class EmailNotConfigured(RuntimeError):
    pass


async def send_email(to: str, subject: str, html: str) -> None:
    """Send one email.

    The resend SDK is synchronous, so it runs in a worker thread to avoid
    blocking the event loop.
    """
    if not settings.RESEND_API_KEY:
        raise EmailNotConfigured(
            "RESEND_API_KEY is not set, so no mail can be sent. Set it in "
            "your environment (see .env.example)."
        )

    resend.api_key = settings.RESEND_API_KEY
    params: resend.Emails.SendParams = {
        "from": settings.EMAIL_FROM,
        "to": [to],
        "subject": subject,
        "html": html,
    }
    if settings.EMAIL_REPLY_TO:
        params["reply_to"] = settings.EMAIL_REPLY_TO

    def _send() -> str | None:
        sent = resend.Emails.send(params)
        return sent.get("id") if isinstance(sent, dict) else None

    message_id = await asyncio.to_thread(_send)
    # Never log the recipient address (API-8); the Resend id finds the message.
    logger.info("Sent %r (resend id %s)", subject, message_id)
