<div align="center">

<img src="assets/images/tahanan_logo.png" alt="Tahanan logo" width="96">

# Tahanan

**Boarding-house tenant and rent management.**

A Flutter app and a TypeScript/Express API for small boarding houses: owners
manage rooms, tenants, and rent; tenants see their own record; the
administrator gets a separate security console.

[![Flutter](https://img.shields.io/badge/Flutter-3.29+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Node.js](https://img.shields.io/badge/Node.js-22+-339933?logo=node.js&logoColor=white)](https://nodejs.org)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-18-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org)
[![CI](https://github.com/Jamester-Mulato/tahanan/actions/workflows/ci.yml/badge.svg)](https://github.com/Jamester-Mulato/tahanan/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-2F6F4E.svg)](LICENSE)

<img src="docs/screenshots/login.png" alt="Tahanan sign-in" width="250">
<img src="docs/screenshots/splash.png" alt="Tahanan launch screen" width="250">

</div>

---

## Overview

A boarding house runs on a small set of facts: who lives in which room, what
they owe, what the owner announced, and what the tenant reported. Tahanan keeps
those facts behind one verified account per person.

- **Owners** register a house, add rooms and tenants, track monthly rent status,
  post announcements, and answer concerns.
- **Tenants** sign in to see their room, rent status, notices, and their own
  security activity, and to raise a concern.
- **Administrators** use a separate `/admin` console for monitoring, account
  operations, and the audit trail.

The account is the only gate to a home address, a government identifier, and
rent records, so registration, sign-in, recovery, and monitoring are hardened
end to end. Every rule is enforced by the API; the Flutter client is never
trusted.

## Highlights

| Area | What is implemented |
|---|---|
| Registration | Core field set, length rules, Title Case names, age check, consent timestamp |
| Identity | Username + password, Google sign-in, email OTP as the second factor |
| Recovery | Security questions, reset OTP, single-use reset grant |
| Passwords | scrypt hashing, strength meter, last 3 passwords refused |
| Abuse control | 3/6/9 lockout tiers, per-IP block, CAPTCHA, honeypot |
| Sessions | Short-lived JWT, rotating refresh token, token-version revocation, idle timeout |
| Data protection | AES-256-GCM for the government ID, HMAC uniqueness lookup |
| Audit | Append-only `auth_events`, `admin_audit`, four-pattern monitoring |
| Admin | Standalone console at `/admin`: monitoring, users, IP blocks, errors, session policy |
| Privacy | RA 10173 notice, purpose for every field, one-year retention |

## Security controls

| # | Threat | Control |
|---|---|---|
| P1 | SQL injection | Parameterised queries only (`$1...`); no string-built SQL |
| P2 | Cross-site scripting | JSON API; every log value rendered as text |
| P3 | CSRF | Bearer JWT, no cookie auth, same-origin guard on state changes |
| P4 | Username enumeration | Identical error text and a dummy scrypt verify |
| P5 | Brute force | 16 / 32 / 64 s lockout tiers; 13 failures per IP blocks it |
| P6 | Session theft | Short JWT, rotating refresh token, `token_version`, idle deadline |
| P7 | Password reuse | `password_history`; last three hashes refused |
| P8 | Automated registration | Hidden honeypot plus a server-verified CAPTCHA |
| P9 | Repudiation | Append-only `auth_events`; trigger rejects UPDATE and DELETE |
| P10 | Information leak | Generic 500; the real stack goes to `backend/logs/error.log` |
| P11 | Secret leak | Secrets in `backend/.env`, git-ignored and never served |
| P12 | Clickjacking | Helmet: `X-Frame-Options: DENY`, `nosniff`, CSP, HSTS |
| P13 | Data breach from a dump | AES-256-GCM ciphertext, random IV, auth tag |

Full reasoning: [`backend/docs/design-decisions.md`](backend/docs/design-decisions.md)
and [`backend/docs/threat-model.md`](backend/docs/threat-model.md).

## Architecture

```text
Flutter app (Android / web)
  lib/                        UI, state, secure storage
        │ JSON + bearer JWT
        ▼
Express API (TypeScript)
  backend/src/                routes, services, policy
        │ pg
        ▼
PostgreSQL 18                 schema, triggers, audit, encryption
```

The API creates and verifies its own database schema, refuses to boot on a
checksum mismatch, and re-checks authorisation on every request.

## Tech stack

| Layer | Choice |
|---|---|
| Client | Flutter 3.29, Material 3, provider, `flutter_secure_storage` |
| API | Node 22, TypeScript, Express 5, Zod, Helmet |
| Database | PostgreSQL 18, `pg`, checksummed migrations |
| Auth | Google ID tokens + Tahanan JWT, scrypt, email OTP |
| Mail | Nodemailer over SMTP, Brevo HTTPS in production |
| Tests | Flutter widget tests, Node test runner |

## Repository layout

```text
lib/            Flutter app
android/ web/   host projects
assets/         logo and Lottie animations
backend/        Express API, SQL, scripts, admin page, tests
docs/           setup, demo flow, glossary, screenshots
test/           Flutter widget tests
```

Detailed map: [`docs/PROJECT_STRUCTURE.md`](docs/PROJECT_STRUCTURE.md).

## Quick start

```powershell
# API
cd backend
npm install
Copy-Item .env.example .env     # set DATABASE_PASSWORD, JWT_SECRET,
                                # ENCRYPTION_KEY, GOOGLE_CLIENT_IDS, SMTP_*
npm run dev

# Flutter app (second terminal, repository root)
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8080
```

The API is at `http://127.0.0.1:8080`; the admin console is at
`http://127.0.0.1:8080/admin`.

Full instructions, environment values, and troubleshooting:
[`docs/LOCAL_SETUP.md`](docs/LOCAL_SETUP.md).

## Demo data

Create the three local demo accounts with your own password:

```powershell
cd backend
$env:SEED_DEMO_PASSWORD = "use-a-real-demo-password"
npx tsx scripts/seed-test-accounts.ts
```

The seeder creates:

| Role | Username | Email |
|---|---|---|
| Admin | `tahananadmin` | `admin@tahanan.local` |
| Owner | `devicetest` | `owner@tahanan.local` |
| Tenant | `hand2372` | `tenant@tahanan.local` |

No password or personal inbox is committed. For local development the OTP is
printed to the API console; set `SMTP_*` to send real mail.

## Documentation

| Document | What it covers |
|---|---|
| [`docs/README.md`](docs/README.md) | Full documentation index |
| [`docs/LOCAL_SETUP.md`](docs/LOCAL_SETUP.md) | Setup, environment, troubleshooting |
| [`docs/DEMO_FLOW.md`](docs/DEMO_FLOW.md) | End-to-end product walkthrough |
| [`docs/GLOSSARY.md`](docs/GLOSSARY.md) | Account, lockout tier, session policy, OTP challenge |
| [`backend/docs/API.md`](backend/docs/API.md) | Routes, payloads, status codes |
| [`backend/docs/admin-console.md`](backend/docs/admin-console.md) | `/admin` tabs and API |
| [`backend/docs/design-decisions.md`](backend/docs/design-decisions.md) | Why each security control exists |
| [`backend/sql/tahanan_dump.sql`](backend/sql/tahanan_dump.sql) | Demo database snapshot |

## Testing

```bash
flutter analyze
flutter test

cd backend
npm run check
npm test
```

## Notes

- Never commit `backend/.env`; only `.env.example` is published.
- Release builds refuse plain-HTTP API URLs.
- The admin console is exempt from the idle timeout so a long session cannot
  lock the only operator out; every privileged action is still audited.
- The government ID is the only reversible field; it is encrypted, never
  logged, and shown only to its owner.

<div align="center">

Built by **Jamester C. Mulato**.

</div>

## License

MIT — see [LICENSE](LICENSE).
