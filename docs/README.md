# Documentation

Everything written for Tahanan lives here or in [`backend/docs/`](../backend/docs/).
The root [`README.md`](../README.md) is the project overview; this page is the
map.

## Start here

| Document | What it covers |
|---|---|
| [`LOCAL_SETUP.md`](LOCAL_SETUP.md) | PostgreSQL, API, Flutter app, admin console and demo accounts |
| [`DEMO_FLOW.md`](DEMO_FLOW.md) | The six-minute live demonstration, in order |
| [`GLOSSARY.md`](GLOSSARY.md) | Account, credential policy, lockout tier, OTP challenge, session policy |
| [`PROJECT_STRUCTURE.md`](PROJECT_STRUCTURE.md) | What each directory is for |

## IT 107 submission

| Document | What it covers |
|---|---|
| [`submission/IT_107 Mulato (Final Activity - Documentation).docx`](submission/IT_107%20Mulato%20%28Final%20Activity%20-%20Documentation%29.docx) | The graded Word document: proposal, threat model, design decisions, privacy note, error mapping, journal, test accounts |
| [`submission/IT107_Tahanan_Demo_Flow.docx`](submission/IT107_Tahanan_Demo_Flow.docx) | Printable version of the demo flow |
| [`../SUBMISSION.md`](../SUBMISSION.md) | Deliverable checklist and repository index |

The Word file is generated from [`build_submission_docx.py`](build_submission_docx.py);
the demo flow is generated from [`build_demo_docx.py`](build_demo_docx.py).

## Security reference

| Document | What it covers |
|---|---|
| [`../backend/docs/threat-model.md`](../backend/docs/threat-model.md) | One row per protection, with how it was tested |
| [`../backend/docs/design-decisions.md`](../backend/docs/design-decisions.md) | Every "Your call" choice and its reasoning |
| [`../backend/docs/privacy-note.md`](../backend/docs/privacy-note.md) | RA 10173 classification and purpose of each field |
| [`../backend/docs/error-message-mapping.md`](../backend/docs/error-message-mapping.md) | Exact user-facing message for every rule |
| [`../backend/docs/handout-checklist.md`](../backend/docs/handout-checklist.md) | Item-by-item handout coverage |
| [`../backend/docs/handout-compliance.md`](../backend/docs/handout-compliance.md) | Summary of how the handout maps to this stack |

## Backend reference

| Document | What it covers |
|---|---|
| [`../backend/docs/API.md`](../backend/docs/API.md) | Routes, payloads and status codes |
| [`../backend/docs/admin-console.md`](../backend/docs/admin-console.md) | `/admin`, its tabs and its API surface |
| [`../backend/docs/seed-table.md`](../backend/docs/seed-table.md) | The seeded values derived from D1 / D2 |
| [`../backend/docs/test-accounts.md`](../backend/docs/test-accounts.md) | Demo accounts and how to restore them |
| [`../backend/docs/development-journal.md`](../backend/docs/development-journal.md) | Earlier working notes behind Appendix C |
| [`../backend/docs/deployment-render-neon.md`](../backend/docs/deployment-render-neon.md) | Render + Neon deployment |
| [`../backend/docs/remote-access.md`](../backend/docs/remote-access.md) | Tailscale access to the local API |
| [`../backend/docs/FLUTTER_INTEGRATION_NOTES.md`](../backend/docs/FLUTTER_INTEGRATION_NOTES.md) | Client/API integration notes |

## Design notes

| Document | What it covers |
|---|---|
| [`app-login-alignment.md`](app-login-alignment.md) | Login-screen alignment work |
| [`ui_reference_prompt.md`](ui_reference_prompt.md) | The visual direction used for the UI |

## Screenshots

| Image | Screen |
|---|---|
| [`screenshots/login.png`](screenshots/login.png) | Sign-in with CAPTCHA, remember-me and OTP hint |
| [`screenshots/splash.png`](screenshots/splash.png) | Launch screen |
