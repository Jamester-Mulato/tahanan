# IT 107 Final Laboratory Project — Submission

**System:** Tahanan — Boarding House Tenant & Rent System
**Student:** Jamester C. Mulato (241-00315, D1 = 1, D2 = 5)
**Repository:** https://github.com/Jamester-Mulato/tahanan

## Deliverable checklist

| # | Requirement | Where it is | State |
|---|---|---|---|
| 1 | Git repository, regular descriptive commits | `github.com/Jamester-Mulato/tahanan` | 67 commits, not a single import |
| 2 | SQL dump, all tables, ≥5 test records | `backend/sql/tahanan_dump.sql` | 25 tables; the 7 named security tables carry 5–49 rows |
| 3 | System Proposal, Appendix A | Document section 2 | Complete; needs the instructor's signature |
| 4 | Threat Model, Appendix B | Document section 3 | 13 rows, P1–P13, one per protection |
| 5 | Design Decisions, every "Your call" | Document section 4 | 14 paragraphs with reasoning |
| 6 | Privacy Note (RA 10173) | Document section 5 | Field-by-field classification and purpose |
| 7 | Error Message Mapping | Document section 6 | Core, system and sign-in/OTP/recovery rules |
| 8 | Development Journal, Appendix C | Document section 7 | Five weekly entries with commit counts |
| 9 | Test accounts | Document section 8 and below | One admin + two users, passwords verified against the dump |

## What is in this repository

| Requirement | Where |
|---|---|
| Written documentation (.docx) | [`docs/submission/IT_107 Mulato (Final Activity - Documentation).docx`](docs/submission/IT_107%20Mulato%20%28Final%20Activity%20-%20Documentation%29.docx) |
| System Proposal (Appendix A) | Document section 2 |
| Seed table (section 2.2) | Document page 1 |
| Threat Model (Appendix B) | Document section 3 |
| Design Decisions (every "Your call") | Document section 4 |
| Privacy Note (RA 10173) | Document section 5 |
| Error Message Mapping | Document section 6 |
| Development Journal (Appendix C) | Document section 7 |
| Test accounts | Document section 8 |
| SQL dump | [`backend/sql/tahanan_dump.sql`](backend/sql/tahanan_dump.sql) |
| Monitoring script | [`backend/scripts/monitor.ts`](backend/scripts/monitor.ts) |
| Demo-account seeder | [`backend/scripts/seed-test-accounts.ts`](backend/scripts/seed-test-accounts.ts) |
| Repeatable test records | [`backend/scripts/seed-demo-evidence.ts`](backend/scripts/seed-demo-evidence.ts) |
| Extra dump records | [`backend/scripts/seed-submission-extras.ts`](backend/scripts/seed-submission-extras.ts) |
| Live attack pack | [`backend/scripts/demo-attacks.ts`](backend/scripts/demo-attacks.ts) |
| Server lockout proof | [`backend/scripts/demo-lockout.ts`](backend/scripts/demo-lockout.ts) |
| Presentation script | [`docs/DEMO_FLOW.md`](docs/DEMO_FLOW.md) and [`docs/submission/IT107_Tahanan_Demo_Flow.docx`](docs/submission/IT107_Tahanan_Demo_Flow.docx) |

The Word file is generated from [`docs/build_submission_docx.py`](docs/build_submission_docx.py)
so the document and the code cannot drift apart:

```powershell
py docs/build_submission_docx.py
```

The generator rewrites the same file the assignment expects, so the
submitted `.docx` is always the current one.

## Rebuild the SQL dump

The dump is a clean demo snapshot: five demo accounts (the three above
plus `tenantdemo1` and `tenantdemo2` as extra test records), the security
evidence, and no real tenant data. It is built in a scratch database so
the working database is never touched:

```powershell
cd backend
$env:DATABASE_NAME = 'tahanan_submission'
npx tsx src/utils/db-init.ts --verify-only
npx tsx scripts/seed-test-accounts.ts
npx tsx scripts/seed-submission-extras.ts
npx tsx scripts/seed-demo-evidence.ts
npx tsx scripts/monitor.ts
& "C:\Program Files\PostgreSQL\18\bin\pg_dump.exe" -h 127.0.0.1 -U postgres `
  -d tahanan_submission --no-owner --no-privileges -f sql/tahanan_dump.sql
Remove-Item Env:DATABASE_NAME
```

## Test accounts

| Role | Username | Password | Inbox |
|---|---|---|---|
| Admin | `tahananadmin` | `Admin#24100315` | jamestermulato+admin@gmail.com |
| User 1 | `devicetest` | `AppTest2026` | jamestermulato+device@gmail.com |
| User 2 | `hand2372` | `Handout#2027` | jamestermulato+h2372@gmail.com |

All three deliver OTPs and alerts to `jamestermulato@gmail.com` through
plus-addressing. Security answers: Q6 `Bahay Kubo`, Q1 `Bantay`, Q3 `Mrs Cruz`.

Reset the three documented accounts at any time (idempotent, safe before
a demo):

```powershell
cd backend
npx tsx scripts/seed-test-accounts.ts
```

The evidence seeder is for a fresh demo database. `auth_events` is
append-only, so running it twice adds a second copy of the sample events
rather than replacing them. `monitor.ts` is safe to re-run: it only writes
a flag once per pattern, target and day.

These are deliberate demo credentials for a school project. No real
deployment uses them.

## Run

```powershell
# API
cd backend
npm install
copy .env.example .env   # then fill in the values
npm run dev

# Flutter app (web)
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8080
```

Secrets live in `backend/.env`, which is git-ignored. `backend/.env.example`
contains placeholders only.

## Verification

```powershell
cd backend
npx tsx scripts/verify-handout.ts   # admin access, idle timeout, CSRF, headers
npx tsx scripts/monitor.ts          # four-pattern detection
```

## Still requires the student

- Signature and date on Appendix A (instructor, Checkpoint 1).
- The live demo and the on-the-spot requirement.
- Commit dates follow the date each area was written; the repository was
  consolidated into one history at the end of the term.
