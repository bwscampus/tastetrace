"""Email bodies.

Plain, inline-styled HTML: every client renders it, nothing to build.
"""

from html import escape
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


STYLE_SMALL = "font-size:13px;color:#666"
STYLE_ITEM = "margin:0 0 12px"

# Signup does not verify addresses, so either email can reach someone who never
# signed up. This line tells them why; neither email includes anything the
# person signing up typed, or they could choose words sent to a stranger.
FOOTER = f"""
      <p style="{STYLE_SMALL}">
        You're getting this because this address was used to create a
        TasteTrace account.
        <a href="https://tastetrace.app/privacy.html">Privacy policy</a>
      </p>"""


def welcome_email() -> tuple[str, str]:
    """Return (subject, html) for the email a new account gets."""
    # Photo logging answers 503 until its flag is on, so don't advertise it.
    if settings.PHOTO_RECOGNITION_ENABLED:
        log_meal = (
            "Take a photo or type in the ingredients. If you use a photo, fill "
            "in any ingredients it may not have captured, such as sauces, "
            "seasonings and oils."
        )
    else:
        log_meal = (
            "Type in the ingredients, including sauces, seasonings and oils."
        )

    video = ""
    if settings.WELCOME_VIDEO_URL:
        url = escape(settings.WELCOME_VIDEO_URL)
        video = f"""
      <p>Watch this short video on the different ways to log meals and
         symptoms:</p>
      <p><a href="{url}" style="{STYLE_BUTTON}">Watch the video</a></p>"""

    html = f"""
    <div style="{STYLE_BODY}">
      <p>Welcome to TasteTrace, your food detective work starts now! I'm
         Taylor, the founder of TasteTrace, and I'm excited to help you start
         finding clues.</p>
      <p>I know how frustrating it is to feel discomfort and not understand
         why. I spent months writing down every meal and symptom in a notebook
         before I finally discovered that gluten was one of my triggers. That's
         why I built TasteTrace: to make finding those answers easier. I hope
         it helps you better understand your body and manage your symptoms.</p>
      <p>Ready to start? Here's how:</p>
      <ol style="padding-left:20px">
        <li style="{STYLE_ITEM}"><strong>Log each meal.</strong> {log_meal}
          Logging specific ingredients gives you the most accurate insights.
          <br><br>
          <strong>Why every ingredient matters:</strong> If you only log
          "sushi," TasteTrace can't tell whether you are sensitive to the rice,
          the fish, the seaweed or the sauce. Listing each one helps the app
          narrow down the possible trigger.</li>
        <li style="{STYLE_ITEM}"><strong>Log symptoms as they begin.</strong>
          Note how strong they are and any details.</li>
        <li style="{STYLE_ITEM}"><strong>Review Trigger Insights.</strong> The
          more consistently you log, the more useful your results will be.</li>
      </ol>{video}
      <p>If you have any questions, simply reply to this email. I'd love to
         hear from you.</p>
      <p>Best,<br>Taylor Josephson</p>
      <p style="{STYLE_SMALL}">
        TasteTrace identifies possible patterns. It does not diagnose allergies
        or medical conditions, or replace medical care. Please do not eat a
        food you may be allergic to in order to test it.
      </p>{FOOTER}
    </div>
    """
    return "Welcome to TasteTrace", html


def check_in_email() -> tuple[str, str]:
    """Return (subject, html) for the email sent two weeks after signup."""
    html = f"""
    <div style="{STYLE_BODY}">
      <p>Hi,</p>
      <p>It's Taylor from TasteTrace. You're two weeks into your food detective
         work, and I'd love to know what clues you've found so far!</p>
      <p>If you've been logging, take a few minutes to look back:</p>
      <ul style="padding-left:20px">
        <li style="{STYLE_ITEM}"><strong>Check Trigger Insights.</strong> Does
          any food keep showing up before you feel bad?</li>
        <li style="{STYLE_ITEM}"><strong>Look at your weekly trends and
          History.</strong> Were some days better than others? In History, an
          orange dot under a day means you logged symptoms, and a blue dot
          means you had none. What was different about your blue dot days?</li>
        <li style="{STYLE_ITEM}"><strong>Share what you find.</strong> Save
          your log as a PDF and bring it to your doctor or dietitian.</li>
      </ul>
      <p>If you haven't logged much, that's okay. Just start again with your
         next meal, and include every ingredient you can.</p>
      <p>What have you noticed so far, even if it's small? Reply and let me
         know. Your feedback helps me make TasteTrace better.</p>
      <p>Best,<br>Taylor Josephson</p>
      <p style="{STYLE_SMALL}">
        TasteTrace identifies possible patterns. It does not diagnose medical
        conditions or replace medical care. Please do not eat a food you may be
        allergic to in order to test it.
      </p>{FOOTER}
    </div>
    """
    return "Two weeks in: what clues have you found?", html
