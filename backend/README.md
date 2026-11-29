# Tahanan API

The Express + PostgreSQL backend for the Tahanan boarding-house app. It owns
every security rule, the account lifecycle, tenancy records and the
append-only audit trail. There is no Flutter code in this directory.

```text
Flutter app  ──►  this API  ──►  PostgreSQL
                      │
                      └──►  SMTP / Brevo (OTP, security alerts)
```

## Run it

```powershell
cd backend
npm install
Copy-Item .env.example .env
npm run dev
```

Health check: `GET http://127.0.0.1:8080/health`

| Command | Purpose |
|---|---|
| `npm run dev` | Hot-reload API |
| `npm run build` | Compile TypeScript to `dist/` |
| `npm start` | Run the compiled build |
| `npm run check` | Type check only |
| `npm test` | Build and run the Node test suites |
| `npx tsx scripts/verify-handout.ts` | Admin gate, idle timeout, CSRF, headers |

## Environment

`.env.example` documents every value. The minimum for a working local run:

```env
DATABASE_HOST=127.0.0.1
DATABASE_PORT=5432
DATABASE_NAME=tahanan
DATABASE_USER=postgres
DATABASE_PASSWORD=...
JWT_SECRET=...                 # 32+ characters
ENCRYPTION_KEY=...             # 32 random bytes, base64
GOOGLE_CLIENT_IDS=...
SMTP_HOST=smtp.gmail.com
SMTP_USER=...
SMTP_PASS=...                  # Gmail app password
```

`RECAPTCHA_ENABLED=false` is acceptable for local tests. `OTP_DEBUG_CODES=true`
prints OTPs to the console; never enable it in production.

## Database

At boot the API creates the database when `DB_AUTO_CREATE=true`, installs
`sql/001_schema.sql` when the schema is missing, verifies its checksum, then
applies the ordered manifest (`008` → `011`). A checksum mismatch stops the boot
with `DATABASE_SCHEMA_MISMATCH`; it never overwrites a drifted database.

`sql/tahanan_dump.sql` is a clean demo snapshot for submission, not a schema
source. The schema pipeline is documented in [`sql/README.md`](sql/README.md).

## Domain model

A role is scoped to a boarding house, never global:

```text
users
  └── boarding_house_memberships ──► boarding_houses
                                        ├── rooms
                                        ├── tenants ──► tenant_room_assignments
                                        ├── announcements
                                        ├── concerns
                                        └── academic_years ──► tenant_monthly_statuses
```

## API surface

| Prefix | Purpose |
|---|---|
| `/api/auth` | CAPTCHA, register, verify, login, OTP, forgot/reset, Google, refresh, logout |
| `/api/me` | Current profile and session |
| `/api/config` | Runtime session policy for clients |
| `/api/boarding-houses` | Create, join, list, update a house |
| `/api/rooms`, `/api/tenants` | Room and tenant records, assignments |
| `/api/status` | Monthly rent status |
| `/api/announcements`, `/api/concerns` | Notices and tenant concerns |
| `/api/dashboard` | Owner and tenant summaries |
| `/api/security/activity` | Per-account security trail |
| `/api/admin/security` | Read-only monitoring for admins |
| `/api/admin/console` | Admin console: overview, users, sessions, tables, audit |
| `/api/client-errors` | Crash reports from the app |

Full request/response details: [`docs/API.md`](docs/API.md).

## Security behaviour

- **Sign-in** — one decision in `services/sign-in.service.ts`: IP blocked,
  account locked, rejected or ok. Routes only map the outcome to JSON.
- **Credentials** — one policy in `services/credential-policy.ts`; the request
  layer, registration validator and domain layer all call it.
- **Lockout** — 3rd, 6th and 9th-plus consecutive failures lock for 16, 32 and
  64 seconds. An expired lock does not reset the streak; a success does.
- **IP block** — 13 failures in 10 minutes block the IP for 10 minutes, in
  memory and in `ip_blocks`.
- **OTP** — six digits, five minutes, three attempts, 60-second resend cooldown,
  four sends per 15 minutes. Only a hash is stored.
- **Sessions** — short JWT plus rotating refresh token. `token_version` kills
  every token on logout-all, password change or admin disable.
- **Idle policy** — runtime value in `app_settings`; admins are exempt so the
  console cannot lock itself out.
- **Audit** — `auth_events` is append-only; a trigger rejects UPDATE and DELETE.
  Privileged console actions go to `admin_audit`.
- **Sensitive field** — the Government ID is AES-256-GCM ciphertext with a
  random IV and an HMAC lookup for uniqueness.

## Scripts

| Script | Purpose |
|---|---|
| `seed-test-accounts.ts` | One admin + two users, idempotent |
| `seed-demo-evidence.ts` | Activity, blocks, history and flags for a fresh demo DB |
| `seed-submission-extras.ts` | Extra users, OTPs, admin audit and client-error rows for the dump |
| `monitor.ts` | Four-pattern report; writes `security_flags` |
| `verify-handout.ts` | Automated admin/CSRF/idle/header checks |
| `demo-attacks.ts` | Live attack pack for the demo |
| `demo-lockout.ts` | Server-side lockout proof |

## Tests

```powershell
npm test
```

Covers the credential policy, the lockout tiers, the username rules and the
sign-in outcome contract.

## Documentation

| Document | What it covers |
|---|---|
| [`docs/API.md`](docs/API.md) | Routes, payloads, status codes |
| [`docs/admin-console.md`](docs/admin-console.md) | `/admin` tabs and API |
| [`docs/deployment-render-neon.md`](docs/deployment-render-neon.md) | Render + Neon |
| [`docs/remote-access.md`](docs/remote-access.md) | Tailscale access |
| [`docs/threat-model.md`](docs/threat-model.md) | Protection-by-protection worksheet |
| [`docs/design-decisions.md`](docs/design-decisions.md) | Every "Your call" choice |
| [`docs/error-message-mapping.md`](docs/error-message-mapping.md) | Exact messages |
| [`docs/privacy-note.md`](docs/privacy-note.md) | RA 10173 classification |
| [`../docs/README.md`](../docs/README.md) | Everything, indexed |

## Deployment

Render runs the API from this directory (`render.yaml` at the repository root);
Neon provides PostgreSQL. Step-by-step:
[`docs/deployment-render-neon.md`](docs/deployment-render-neon.md).
