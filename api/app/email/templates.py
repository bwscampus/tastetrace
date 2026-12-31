"""Email bodies.

Plain, inline-styled HTML: every client renders it, nothing to build.
"""

from urllib.parse import quote

from app.config import settings

STYLE_BODY = (
    "font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;"
    "line-height:1.5;color:#1a1a1a;max-width:480px;margin:0 auto;padding:24px"
)
STYLE_BUTTON = (
    "display:inline-block;padding:12px 24px;background:#0A0E1A;color:#fff;"
    "text-decoration:none;border-radius:8px;font-weight:600;margin:20px 0"
)


def reset_password_url(token: str) -> str:
    return f"{settings.PUBLIC_BASE_URL.rstrip('/')}/?reset_token={quote(token)}"


def reset_password_email(token: str) -> tuple[str, str]:
    """Return (subject, html) for a password reset."""
    url = reset_password_url(token)
    minutes = settings.RESET_TOKEN_LIFETIME_SECONDS // 60
    html = f"""
    <div style="{STYLE_BODY}">
      <h2 style="margin:0 0 12px">Reset your password</h2>
      <p>We received a request to reset your {settings.APP_NAME} password.
         This link expires in {minutes} minutes and can only be used once.</p>
      <p><a href="{url}" style="{STYLE_BUTTON}">Choose a new password</a></p>
      <p style="font-size:13px;color:#666">
        If the button doesn't work, paste this into your browser:<br>
        <span style="word-break:break-all">{url}</span>
      </p>
      <p style="font-size:13px;color:#666">
        Didn't ask for this? You can ignore this email — your password stays
        as it is.
      </p>
    </div>
    """
    return f"Reset your {settings.APP_NAME} password", html


def welcome_email() -> tuple[str, str]:
    """Return (subject, html) for the email a new account gets.

    Takes no arguments on purpose. Signup does not verify the address, so
    anyone can have this sent to a stranger; putting the submitted name in it
    would let them choose some of the words too.
    """
    html = f"""
    <div style="{STYLE_BODY}">
      <h2 style="margin:0 0 12px">Welcome to TasteTrace</h2>
      <p>Thanks for signing up. TasteTrace helps you spot patterns between
         what you eat and how you feel. Here's how to get started:</p>
      <ol style="padding-left:20px">
        <li><strong>Log your meals.</strong> Include ingredients and how the
            food was cooked when you know them.</li>
        <li><strong>Log symptoms when they happen.</strong> Timing matters, so
            sooner is better.</li>
        <li><strong>Give it a couple of weeks.</strong> The more you log, the
            more there is to find patterns in.</li>
      </ol>
      <p style="font-size:13px;color:#666">
        TasteTrace suggests possible patterns. It doesn't diagnose or treat any
        condition, so talk to a clinician about health concerns.
      </p>
      <p style="font-size:13px;color:#666">
        You're getting this because this address was used to create a
        TasteTrace account.
        <a href="https://tastetrace.app/privacy.html">Privacy policy</a>
      </p>
    </div>
    """
    return "Welcome to TasteTrace", html
