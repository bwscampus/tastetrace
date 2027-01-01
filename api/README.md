# TasteTrace API

The backend for the TasteTrace iOS app: accounts, the food and symptom log,
and the analytics behind the digests. Built from the `fastapi-backend` skill
template (fastapi-users, async SQLAlchemy, Alembic, Railway).

This is the only backend. The Express + React web app that used to sit in
`../app` was retired on 2026-10-07; its one surviving responsibility, the
landing page's waitlist, is `app/routers/waitlist.py` here.

## Local development

```bash
uv sync
cp .env.example .env

docker run -d --name tt-pg-py -e POSTGRES_PASSWORD=test -p 55435:5432 postgres:18-alpine
# then set DATABASE_URL in .env to
#   postgresql+asyncpg://postgres:test@localhost:55435/postgres

uv run alembic upgrade head
uv run uvicorn app.main:app --reload --port 8000
uv run pytest
```

With the server running, the Swift client's end-to-end checker exercises every
endpoint the app uses:

```bash
cd ../ios/Packages/TasteTraceAPI && swift run apismoke http://localhost:8000
```

## Layout

```
app/
  auth/        fastapi-users: users, sessions, cookie + bearer transports
  domain/      pure logic — the analytics and the shared constants
  services/    everything that touches the database
  routers/     one module per resource
  models.py    project tables (auth tables live in auth/models.py)
  schemas.py   camelCase wire models
```

`app/domain` holds no I/O, so the rules that decide what the app shows are
testable on their own; `tests/test_domain_*.py` pins them to the numbers the
product was designed around.

## Conventions worth knowing

- **Auth.** The app signs in at `POST /api/auth/bearer/login` — form-encoded,
  following the OAuth2 password flow — and sends the token as
  `Authorization: Bearer`. Browsers can use the cookie routes instead; both
  mint the same revocable session rows, so a logout or password reset ends
  either. Passwords need 8 characters.
- **camelCase.** Responses are camelCase so the Swift models decode directly.
  Dictionary *keys* are data and are never renamed: the coverage slots
  (`Breakfast`), the timing windows (`0to4h`), the day-keyed markers.
- **Dates.** Timestamps are ISO-8601 UTC with exactly three fractional digits,
  which is what the client's decoder accepts. A `date` column holds the local
  calendar day an entry belongs to, derived server-side from the timestamp and
  the request's `tz`; the analytics bucket by it.
- **Ownership.** Every query filters on the user; someone else's row is a 404.
- **AI.** `OPENAI_API_KEY` is optional. Without it — or on a timeout, error
  or refusal — the Food Suspect Digest summary is written from a template
  instead, and the endpoint still succeeds.

## Deploying

Railpack builds from `pyproject.toml` and `.python-version`; the `Procfile`
runs `alembic upgrade head` before the server starts, so migrations must stay
backward compatible with the running version (add a nullable column, deploy,
then stop writing the old one). See the skill's `references/railway.md`.

After migrations, the `Procfile` runs `python -m app.db_roles`, which keeps the
least-privilege `app_rw` / `app_rw_login` roles in place. To make the API actually
connect as `app_rw_login`, follow the cut-over in the root README ("Database
roles"). It is not applied in production yet. Session tokens are stored hashed
(`app/auth/tokens.py`, migration 0004).

This service and the static landing page are the only two in the Railway
project.

```bash
railway add --database postgres                      # its own database
railway add --service tastetrace-api --repo bwscampus/tastetrace
# root directory must be /api — set it on the service, then:
railway variables --service tastetrace-api \
  --set ENVIRONMENT=production \
  --set APP_NAME="TasteTrace API" \
  --set PUBLIC_BASE_URL=https://<host> \
  --set ALLOWED_HOSTS=<host>,healthcheck.railway.app,<service>.railway.internal \
  --set SECRET_KEY="$(python3 -c 'import secrets; print(secrets.token_urlsafe(48))')" \
  --set PASSWORD_RESET_ENABLED=false \
  --set OPENAI_API_KEY=sk-xxx               # optional; without it the digest
                                            # summary uses the written template
```

`DATABASE_URL` comes from the Postgres service; `config.py` rewrites its
`postgresql://` scheme for asyncpg. Afterwards run `railway config pull` so
`.railway/railway.ts` matches what is running.

`ALLOWED_HOSTS` must include **`healthcheck.railway.app`**. Railway probes the
health endpoint with that `Host` header, and `TrustedHostMiddleware` answers an
unlisted host with 400 before the route runs — the deploy then sits in
`DEPLOYING`, retrying, until the health-check timeout, which reads like a slow
build. A 400 on `/api/health` in the deploy logs, answered in well under a
millisecond, is the signature.

**Production refuses to boot** without `SECRET_KEY` (32+ characters), a real
`ALLOWED_HOSTS`, and an https `PUBLIC_BASE_URL`. It also requires
`RESEND_API_KEY` unless `PASSWORD_RESET_ENABLED=false`, which drops the two
password-reset routes so they 404 rather than answering 202 and delivering
nothing. The iOS app has no reset screen, so the deployed service currently
runs with reset off; set the key and flip the flag on in one deploy to enable
it. Verify a deploy with:

```bash
curl https://<host>/api/health
cd ../ios/Packages/TasteTraceAPI && swift run apismoke https://<host>
```

Then point `ios/Config/Debug.xcconfig` at the host and rebuild.

### When a deploy is skipped

Railway waits for every GitHub check on the commit, the iOS build included. If
any of them fails it marks the deploy "Skipped - CI check suite failed", and it
did not pick the commit up again when the iOS build was re-run and passed
(2026-12-31). To get the API out, either use "Deploy Latest Commit" on
`tastetrace-api` in Railway, or merge another change under `api/` into `main`.

### Barcode lookup

`POST /api/foods/barcode` finds a packaged food's name and ingredients
(`app/barcode/`). It asks Open Food Facts, which needs no key, then USDA's
Branded Foods if `USDA_API_KEY` is set (free:
<https://fdc.nal.usda.gov/api-key-signup>). `OPENAI_API_KEY` is not involved.
Only the barcode number is sent, and it is kept out of the logs.

### Welcome and two-week emails

- `WELCOME_EMAIL_ENABLED=true`: each new account gets one email at signup.
- `CHECK_IN_EMAIL_ENABLED=true`: each account gets one email 14 days after
  signup, sent by an hourly loop in the API process (`app/email/check_in.py`).
  Accounts already more than 17 days old when it is switched on are skipped.

The words are in `app/email/templates.py`. Both ask people to reply, so make
sure someone reads the reply address. To turn them on:

1. In Resend, add `tastetrace.app` and create the DNS records it lists. Wait
   until the domain shows as verified.
2. Set these on `tastetrace-api` in Railway:
   - `RESEND_API_KEY` (sealed)
   - `EMAIL_FROM`, e.g. `TasteTrace <hello@tastetrace.app>`
   - `EMAIL_REPLY_TO`, if replies should reach a different inbox
   - `WELCOME_VIDEO_URL`, the how-to video; the line is left out until it is set
   - `WELCOME_EMAIL_ENABLED=true` and/or `CHECK_IN_EMAIL_ENABLED=true`

Production refuses to boot with either flag on and no key, or with the
`resend.dev` sender. The welcome email goes out after signup has answered,
so a Resend outage is logged (`Failed to send welcome email`) and never blocks
an account; it is not retried. A failed two-week email is retried hourly for up
to three days. `@example.com` addresses are skipped. The welcome email mentions
photo logging only while `PHOTO_RECOGNITION_ENABLED` is on.
