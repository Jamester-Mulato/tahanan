# Project structure

Tahanan is one repository with two runtimes: a Flutter client and a
TypeScript/Express API backed by PostgreSQL.

## Published tree

```text
.
├── lib/                      Flutter app
│   ├── core/                 colours, theme, motion, server config
│   ├── models/               API models
│   ├── routing/              page transitions
│   ├── screens/              sign-in, registration, owner and tenant screens
│   ├── services/             API client, token store, error reporter
│   ├── state/                app and session state
│   ├── widgets/              shared UI, fields, dialogs, idle guard
│   └── main.dart             entry point
├── android/                  Android host project
├── web/                      Web host project
├── assets/                   logo and Lottie animations
├── test/                     Flutter widget tests
├── backend/
│   ├── src/
│   │   ├── config/           environment and database pool
│   │   ├── middleware/       auth, CSRF, admin gate, errors
│   │   ├── routes/           HTTP routes
│   │   ├── security/         registration rules, crypto, questions
│   │   ├── services/         domain logic (sign-in, OTP, reset, tenants)
│   │   ├── utils/            password hashing, DB bootstrap, helpers
│   │   └── server.ts         API entry point
│   ├── sql/                  schema, ordered migrations, demo snapshot
│   ├── scripts/              seeders, monitor, verification, demo attacks
│   ├── public/admin.html     admin console at /admin
│   ├── docs/                 backend reference documentation
│   ├── test/                 Node test runner suites
│   └── package.json
├── docs/
│   ├── README.md             documentation index
│   ├── LOCAL_SETUP.md        full local setup
│   ├── DEMO_FLOW.md          product walkthrough
│   ├── GLOSSARY.md           domain and design terms
│   ├── PROJECT_STRUCTURE.md  this file
│   ├── screenshots/          curated app screenshots
│   ├── app-login-alignment.md
│   └── ui_reference_prompt.md
├── README.md                 project landing page
├── render.yaml               Render blueprint
└── pubspec.yaml              Flutter dependencies
```

## Runtime split

```text
Flutter app (Android / web)
        │ JSON over HTTP(S), bearer JWT
        ▼
Express API  ───►  PostgreSQL
        │
        └──►  SMTP / Brevo  (OTP and security alerts)

Browser ───► /admin ───► same API (admin-only routes)
```

The API owns every rule. The Flutter client mirrors messages and validates
early for a better experience, but it is never trusted.

## Where a change goes

| Change | Primary file |
|---|---|
| Registration rule | `backend/src/security/registration.ts` |
| Username / password policy | `backend/src/services/credential-policy.ts` |
| Sign-in decision or lockout | `backend/src/services/sign-in.service.ts` |
| OTP issue, verify or resend | `backend/src/services/login-otp.service.ts` |
| Recovery questions | `backend/src/services/password-reset-flow.service.ts` |
| Encryption or lookup hash | `backend/src/security/crypto.ts` |
| Session / idle check | `backend/src/middleware/auth.ts` |
| IP throttle | `backend/src/services/throttle.service.ts` |
| Admin monitoring API | `backend/src/routes/admin.routes.ts` |
| Admin console | `backend/public/admin.html` |
| Schema | `backend/sql/001_schema.sql` + numbered migration |
| Demo data | `backend/scripts/seed-*.ts` |
| App screen | `lib/screens/` |
| Theme | `lib/core/app_theme.dart` |

## Local-only artefacts

These exist on a development machine but are intentionally not published:

| Path | Why |
|---|---|
| `shots/` | Debug screenshots and widget-test logs |
| `docs/*.png` | UI iteration captures; only `docs/screenshots/` is curated |
| `backend/lib/`, `backend/pubspec.*`, `backend/web/`, `backend/assets/` | Leftover Flutter template, unused by the API |
| `PROJECT_STRUCTURE.txt` | Superseded by this file |
| `.env`, `build/`, `.dart_tool/`, `*.log` | Secrets and build output |

The published repository is the curated view; the working machine keeps the
full set for local iteration.
