# Local setup

Everything needed to run Tahanan on one machine: PostgreSQL, the Express API,
the Flutter app, and the admin console.

## Prerequisites

| Tool | Version | Notes |
|---|---|---|
| Flutter | 3.29+ | Android SDK for the phone build, Chrome for the web build |
| Node.js | 20+ | The API is TypeScript run with `tsx` |
| PostgreSQL | 18 | Local service, Docker, or a managed provider |
| Git | any | — |

## 1. Database

The API can create and initialise its own database. For a local PostgreSQL
install, copy the environment file and set the password:

```powershell
cd backend
Copy-Item .env.example .env
```

```env
DATABASE_HOST=127.0.0.1
DATABASE_PORT=5432
DATABASE_NAME=tahanan
DATABASE_USER=postgres
DATABASE_PASSWORD=your-postgres-password
```

At boot the API:

1. connects to the `postgres` database;
2. creates `DATABASE_NAME` when `DB_AUTO_CREATE=true`;
3. applies `sql/001_schema.sql` when the schema is missing;
4. verifies the bundled schema checksum;
5. applies the ordered migrations in the manifest;
6. refuses to start on a checksum mismatch (`DATABASE_SCHEMA_MISMATCH`).

The checksum guard means a drifted database is never silently overwritten.

Managed Postgres (Neon, Render, Supabase): set `DATABASE_URL` instead of the
`DATABASE_*` fields and set `DB_AUTO_CREATE=false`. The provider creates the
database; TLS is enabled automatically.

## 2. API

```powershell
cd backend
npm install
npm run dev
```

Health check:

```text
GET http://127.0.0.1:8080/health
```

Useful commands:

| Command | Purpose |
|---|---|
| `npm run dev` | API with hot reload |
| `npm run build` | Compile to `dist/` |
| `npm start` | Run the compiled build |
| `npm run check` | TypeScript check only |
| `npm test` | Build and run the backend tests |
| `npx tsx scripts/verify-security-controls.ts` | Admin access, idle timeout, CSRF, headers |

### Required environment values

| Variable | Why |
|---|---|
| `JWT_SECRET` | Signs access tokens; 32 characters minimum |
| `GOOGLE_CLIENT_IDS` | Google sign-in audiences; comma-separated |
| `ENCRYPTION_KEY` | 32 random bytes, base64; encrypts the Government ID |
| `SMTP_*` | OTP and security-alert delivery |
| `RECAPTCHA_*` | Human check; set `RECAPTCHA_ENABLED=false` only for local tests |

If SMTP is unavailable, the challenge is still created and the failure is
logged as `OTP_DELIVERY_FAILED`. Set `OTP_DEBUG_CODES=true` on a local demo box
to print the code to the API console. Never enable it in production.

## 3. Flutter app

From the repository root:

```powershell
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8080
```

Android emulator:

```powershell
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080
```

Physical phone on the same network:

```powershell
flutter run --dart-define=API_BASE_URL=http://192.168.x.x:8080
```

Release builds refuse a plain-HTTP API URL; loopback hosts are exempt.

## 4. Demo accounts

Seed the three local accounts with a password you choose:

```powershell
cd backend
$env:SEED_DEMO_PASSWORD = "use-a-real-demo-password"
npx tsx scripts/seed-test-accounts.ts
```

| Role | Username | Email |
|---|---|---|
| Admin | `tahananadmin` | `admin@tahanan.local` |
| Owner | `devicetest` | `owner@tahanan.local` |
| Tenant | `hand2372` | `tenant@tahanan.local` |

Security answers: Q6 `Bahay Kubo`, Q1 `Bantay`, Q3 `Mrs Cruz`.

No password or personal inbox is committed. For local development the OTP is
printed to the API console; set `SMTP_*` to send real mail.

## 5. Admin console

Open `http://127.0.0.1:8080/admin`. The page uses the same username, password
and email OTP as the app, then refuses any account where `is_admin` is false.

The console covers monitoring, the activity log, users, IP blocks, the client
error log, the database browser and the runtime session policy. Every
privileged action is appended to `admin_audit`.

## 6. Monitoring and evidence

```powershell
cd backend
npx tsx scripts/monitor.ts        # four-pattern report, writes security_flags
npx tsx scripts/seed-demo-evidence.ts
```

`seed-demo-evidence.ts` is meant for a fresh demo database: `auth_events` is
append-only, so a second run adds a second copy of the sample events.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `DATABASE_SCHEMA_MISMATCH` | The database was changed outside the manifest | Point `DATABASE_NAME` at a fresh database or apply the migrations deliberately |
| `password authentication failed` | Wrong `DATABASE_PASSWORD` | Fix `backend/.env`; the API is otherwise healthy |
| OTP never arrives | SMTP rejected, or the app password expired | Read the API log for `OTP_DELIVERY_FAILED`; re-issue the Gmail app password |
| CAPTCHA always fails | `RECAPTCHA_*` keys do not match the host | Add `localhost` / `127.0.0.1` in the reCAPTCHA admin console |
| Flutter web cannot reach the API | Wrong `API_BASE_URL` or CORS | Start the API on 8080 and add the web origin to `CORS_ORIGINS` |
| Console session expired | Admin idle exemption not applied | Confirm the account has `is_admin = true` |

Deployment: see [`backend/docs/deployment-render-neon.md`](../backend/docs/deployment-render-neon.md)
and [`backend/docs/remote-access.md`](../backend/docs/remote-access.md).
