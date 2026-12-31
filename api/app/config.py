"""Application settings.

Everything is read from the environment once, at import, and validated
immediately. A production deploy with a missing secret fails at boot with a
clear message instead of at 2am on the first request that needs it.
"""

from functools import lru_cache
from typing import Annotated, Literal

from pydantic import Field, computed_field, field_validator, model_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict

INSECURE_SECRET = "dev-insecure-change-me"


# pydantic-settings JSON-decodes complex fields in the source layer, before
# any field validator runs, so ALLOWED_ORIGINS="http://a,http://b" fails with
# an opaque parse error. NoDecode hands us the raw string to split ourselves —
# commas are what people actually type into a Railway variable box.
CsvList = Annotated[list[str], NoDecode]


def _split_csv(value):
    """Accept `a,b,c` as well as a JSON list."""
    if isinstance(value, str):
        value = value.strip()
        if not value:
            return []
        if value.startswith("["):
            return value
        return [item.strip() for item in value.split(",") if item.strip()]
    return value


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env", env_file_encoding="utf-8", extra="ignore"
    )

    ENVIRONMENT: Literal["development", "test", "production"] = "development"
    APP_NAME: str = "app"
    VERSION: str = "0.1.0"

    SECRET_KEY: str = INSECURE_SECRET
    DATABASE_URL: str = (
        "postgresql+asyncpg://postgres:postgres@localhost:5432/app"
    )
    # Owner credentials for migrations and app_db_roles. In production the
    # app's DATABASE_URL is the restricted app_rw_login role (no DDL), so
    # schema changes need a separate URL. Unset means "same as DATABASE_URL".
    MIGRATION_DATABASE_URL: str | None = None
    # Password for the app_rw_login role, created by `python -m app.db_roles`.
    # Unset (dev, tests) skips creating the login role.
    APP_DB_PASSWORD: str | None = None
    PUBLIC_BASE_URL: str = "http://localhost:8000"

    ALLOWED_ORIGINS: CsvList = Field(default_factory=list)
    ALLOWED_HOSTS: CsvList = Field(default_factory=lambda: ["*"])

    RESEND_API_KEY: str | None = None
    EMAIL_FROM: str = "onboarding@resend.dev"

    # Where replies go. Set it when EMAIL_FROM is an address nobody reads, or
    # when the inbox people should reach lives somewhere else (a Gmail account,
    # say, which Resend cannot send *from*). Unset: replies go to EMAIL_FROM.
    EMAIL_REPLY_TO: str | None = None

    # One email to each new account, sent after /register has answered. Off by
    # default: it needs a Resend key and a verified sending domain first.
    WELCOME_EMAIL_ENABLED: bool = False
    # The how-to video linked from the welcome email. Unset leaves the line out.
    WELCOME_VIDEO_URL: str | None = None
    # One email to each account two weeks after signup (app/email/check_in.py).
    CHECK_IN_EMAIL_ENABLED: bool = False

    # Turning password reset off drops the two reset routes entirely (404
    # rather than a 202 that delivers nothing) and lets production boot without
    # a Resend key. The iOS app has no reset screen yet; turn this back on with
    # the key in the same deploy.
    PASSWORD_RESET_ENABLED: bool = True

    SESSION_COOKIE_NAME: str = "session"
    SESSION_LIFETIME_SECONDS: int = 60 * 60 * 24 * 14  # 14 days
    RESET_TOKEN_LIFETIME_SECONDS: int = 60 * 60  # 1 hour

    # Optional. Without it the AI summary falls back to a written template and
    # photo recognition reports itself unavailable. Deliberately not required in
    # production: the product has to keep working without a model.
    OPENAI_API_KEY: str | None = None
    # A short paragraph off numbers that are already computed, so the cheap
    # model is the right one. It also supports effort "none", which this uses.
    SYNTHESIS_MODEL: str = "gpt-6-luna"
    SYNTHESIS_TIMEOUT_SECONDS: float = 8.0
    SYNTHESIS_RATE_LIMIT_SECONDS: int = 30

    # Reading a meal photo. The model is named separately from the summary's
    # because ai_syntheses records which model wrote each summary, and the two
    # should be able to move apart.
    # Off by default, deliberately. docs/SECURITY-GAPS.md carries PRIV-1 as an
    # open High: no privacy policy, while this collects health data. A camera
    # that sends meal photos to a third party widens that, so the route answers
    # 503 until someone turns this on, and nothing can expose it by accident.
    PHOTO_RECOGNITION_ENABLED: bool = False
    # The flagship instead, deliberately. Misreading a plate puts a wrong
    # ingredient into the correlation engine, where it becomes a wrong suspect
    # weeks later — the one place here where accuracy is worth paying for.
    PHOTO_MODEL: str = "gpt-6-astra"
    # Vision plus a structured reply is slower than the summary's 8s, and still
    # well inside URLSession's 60s default on the phone.
    PHOTO_TIMEOUT_SECONDS: float = 20.0
    PHOTO_RATE_LIMIT_SECONDS: int = 10
    PHOTO_DAILY_LIMIT: int = 40
    # 4 MiB of image. A 1568px JPEG from the app is a few hundred KB, so this is
    # generous; it exists to bound what we are willing to decode.
    MAX_PHOTO_BYTES: int = 4 * 1024 * 1024

    # Barcode lookup. Open Food Facts needs no key; USDA's free one
    # (https://fdc.nal.usda.gov/api-key-signup) adds a second place to look.
    USDA_API_KEY: str | None = None
    # Open Food Facts asks every app to say who it is.
    FOOD_LOOKUP_USER_AGENT: str = "TasteTrace/1.0 (https://tastetrace.app)"
    BARCODE_TIMEOUT_SECONDS: float = 6.0

    # The landing page is a different origin, so the waitlist endpoint answers
    # CORS for itself. Deliberately NOT ALLOWED_ORIGINS: that installs the shared
    # CORS middleware with credentials across every route, auth included, for the
    # sake of one public form. The iOS client is not a browser and needs none.
    WAITLIST_ORIGINS: CsvList = Field(
        default_factory=lambda: [
            "https://tastetrace.app",
            "https://www.tastetrace.app",
            "https://tastetrace.up.railway.app",
        ]
    )

    # Every request body, not just a field. The photo route sets its own larger
    # ceiling; this is what stops any other route buffering whatever is sent.
    MAX_REQUEST_BYTES: int = 1024 * 1024

    RATE_LIMIT_LOGIN: str = "10/minute"
    RATE_LIMIT_FORGOT_PASSWORD: str = "5/hour"
    RATE_LIMIT_REGISTER: str = "10/hour"
    # Per IP, in middleware, so a flood never reaches the body decode.
    RATE_LIMIT_MEAL_PHOTO: str = "20/hour"
    RATE_LIMIT_WAITLIST: str = "20/hour"
    # Open Food Facts allows this server about 100 lookups a minute in total.
    RATE_LIMIT_BARCODE: str = "20/minute"

    # Extra CSP sources a project needs on top of the strict 'self' baseline.
    CSP_ALLOW_INLINE_STYLES: bool = False
    CSP_STYLE_SRC_EXTRA: CsvList = Field(default_factory=list)
    CSP_FONT_SRC_EXTRA: CsvList = Field(default_factory=list)
    CSP_IMG_SRC_EXTRA: CsvList = Field(default_factory=list)
    CSP_CONNECT_SRC_EXTRA: CsvList = Field(default_factory=list)

    _csv_fields = field_validator(
        "ALLOWED_ORIGINS",
        "ALLOWED_HOSTS",
        "WAITLIST_ORIGINS",
        "CSP_STYLE_SRC_EXTRA",
        "CSP_FONT_SRC_EXTRA",
        "CSP_IMG_SRC_EXTRA",
        "CSP_CONNECT_SRC_EXTRA",
        mode="before",
    )(_split_csv)

    @field_validator("DATABASE_URL", "MIGRATION_DATABASE_URL", mode="before")
    @classmethod
    def _coerce_async_driver(cls, value: str) -> str:
        """Railway hands out `postgresql://`; async SQLAlchemy needs asyncpg.

        Getting this wrong produces `InvalidRequestError: The asyncio extension
        requires an async driver`, which reads like a code bug rather than a
        URL scheme problem. Fix it here, once.
        """
        if isinstance(value, str):
            for prefix in ("postgresql://", "postgres://"):
                if value.startswith(prefix):
                    return "postgresql+asyncpg://" + value[len(prefix):]
        return value

    @computed_field
    @property
    def is_production(self) -> bool:
        return self.ENVIRONMENT == "production"

    @property
    def migration_database_url(self) -> str:
        return self.MIGRATION_DATABASE_URL or self.DATABASE_URL

    @computed_field
    @property
    def sync_database_url(self) -> str:
        """Alembic runs migrations synchronously."""
        return self.DATABASE_URL.replace("+asyncpg", "")

    @computed_field
    @property
    def cookie_secure(self) -> bool:
        return self.is_production

    @model_validator(mode="after")
    def _production_requires_real_config(self) -> "Settings":
        if not self.is_production:
            return self

        problems: list[str] = []
        if self.SECRET_KEY == INSECURE_SECRET or len(self.SECRET_KEY) < 32:
            problems.append(
                "SECRET_KEY must be set to a random value of at least 32 "
                "characters (try: python -c 'import secrets; "
                "print(secrets.token_urlsafe(48))')"
            )
        if self.PASSWORD_RESET_ENABLED and not self.RESEND_API_KEY:
            problems.append(
                "RESEND_API_KEY is required: password reset cannot send mail "
                "without it (or set PASSWORD_RESET_ENABLED=false to drop the "
                "reset routes)"
            )
        if (self.WELCOME_EMAIL_ENABLED or self.CHECK_IN_EMAIL_ENABLED) and (
            not self.RESEND_API_KEY
            or self.EMAIL_FROM.strip().rstrip(">").endswith("@resend.dev")
        ):
            problems.append(
                "WELCOME_EMAIL_ENABLED and CHECK_IN_EMAIL_ENABLED need "
                "RESEND_API_KEY and an EMAIL_FROM on a domain verified in Resend: the resend.dev sender only "
                "delivers to the Resend account owner"
            )
        if self.ALLOWED_HOSTS == ["*"]:
            problems.append(
                "ALLOWED_HOSTS must name your real host(s), not '*'"
            )
        if self.PUBLIC_BASE_URL.startswith("http://"):
            problems.append(
                "PUBLIC_BASE_URL must be https:// in production — reset links "
                "are built from it"
            )

        if problems:
            raise ValueError(
                "Refusing to start in production:\n  - "
                + "\n  - ".join(problems)
            )
        return self

    def content_security_policy(self) -> str:
        style = ["'self'", *self.CSP_STYLE_SRC_EXTRA]
        if self.CSP_ALLOW_INLINE_STYLES:
            style.append("'unsafe-inline'")

        directives = {
            "default-src": ["'self'"],
            "script-src": ["'self'"],
            "style-src": style,
            "font-src": ["'self'", *self.CSP_FONT_SRC_EXTRA],
            "img-src": ["'self'", "data:", *self.CSP_IMG_SRC_EXTRA],
            "connect-src": ["'self'", *self.CSP_CONNECT_SRC_EXTRA],
            "frame-ancestors": ["'none'"],
            "base-uri": ["'self'"],
            "form-action": ["'self'"],
            "object-src": ["'none'"],
        }
        return "; ".join(f"{k} {' '.join(v)}" for k, v in directives.items())


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
