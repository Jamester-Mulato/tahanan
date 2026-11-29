/**
 * Fills the tables the SQL dump must demonstrate but a normal demo does not
 * exercise on its own: two extra test users (so `users` has five records),
 * expired OTP rows, and sample admin-audit and client-error rows.
 *
 * Idempotent: each block runs only when its table has no rows yet, so it is
 * safe to re-run. Intended for a fresh demo database, not production.
 *
 * Run (against the submission database):
 *   $env:DATABASE_NAME = 'tahanan_submission'
 *   npx tsx scripts/seed-submission-extras.ts
 */
import { query, pool } from "../src/config/db";
import { hashPassword } from "../src/utils/password";

const TEST_NET = ["203.0.113.10", "203.0.113.11", "203.0.113.12", "203.0.113.13", "203.0.113.14"];
const UA = {
  browser: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36",
  mobile: "Tahanan/1.0 (Android 14; SM-A155F)"
};

const EXTRA_USERS = [
  {
    username: "tenantdemo1",
    email: "jamestermulato+tenant1@gmail.com",
    displayName: "Tenant Demo One",
    password: "Tenant#2026A",
    idNumber: "2026-0002"
  },
  {
    username: "tenantdemo2",
    email: "jamestermulato+tenant2@gmail.com",
    displayName: "Tenant Demo Two",
    password: "Tenant#2026B",
    idNumber: "2026-0003"
  }
];

const ANSWERS: Array<[string, string]> = [
  ["Q6", "Bahay Kubo"],
  ["Q1", "Bantay"],
  ["Q3", "Mrs Cruz"]
];

async function count(table: string): Promise<number> {
  const result = await query<{ n: number }>(`SELECT count(*)::int AS n FROM ${table}`);
  return result.rows[0]?.n ?? 0;
}

async function ensureUser(user: (typeof EXTRA_USERS)[number]): Promise<string> {
  const existing = await query<{ id: string }>(
    "SELECT id FROM users WHERE lower(username) = lower($1)",
    [user.username]
  );

  let id = existing.rows[0]?.id;
  if (!id) {
    const inserted = await query<{ id: string }>(
      `INSERT INTO users
         (auth_provider, auth_provider_uid, email, display_name, username,
          password_hash, status, is_admin, id_number, email_verified_at,
          privacy_consent_at, password_changed_at)
       VALUES ('password', $2, $2, $3, $1, $4, 'active', FALSE, $5, now(), now(), now())
       RETURNING id`,
      [
        user.username,
        user.email,
        user.displayName,
        await hashPassword(user.password),
        user.idNumber
      ]
    );
    id = inserted.rows[0]!.id;
    console.log(`created ${user.username}`);
  }

  for (const [question, answer] of ANSWERS) {
    await query(
      `INSERT INTO security_answers (user_id, question_key, answer_hash)
       VALUES ($1, $2, $3)
       ON CONFLICT (user_id, question_key) DO NOTHING`,
      [id, question, await hashPassword(answer.toLowerCase())]
    );
  }

  return id;
}

async function seedOtps(userId: string): Promise<void> {
  if ((await count("login_otps")) > 0) return;

  const rows: Array<[string, boolean, number, number]> = [
    ["login", true, 0, 1],
    ["login", true, 3, 2],
    ["register", true, 0, 1],
    ["register", true, 3, 3],
    ["reset", true, 0, 1],
    ["reset", true, 3, 2]
  ];

  for (const [purpose, used, attempts, daysAgo] of rows) {
    await query(
      `INSERT INTO login_otps
         (user_id, code_hash, expires_at, purpose, attempts, used, resend_count,
          last_sent_at, created_at, ip_address, user_agent)
       VALUES ($1, $2, now() - ($3 || ' days')::interval, $4, $5, $6, $7,
               now() - ($3 || ' days')::interval,
               now() - ($3 || ' days')::interval, $8, $9)`,
      [
        userId,
        await hashPassword("000000"),
        String(daysAgo),
        purpose,
        attempts,
        used,
        attempts === 3 ? 3 : 0,
        TEST_NET[2],
        UA.browser
      ]
    );
  }
}

async function seedAdminAudit(adminId: string, targetId: string): Promise<void> {
  if ((await count("admin_audit")) > 0) return;

  const rows: Array<[string, string | null, unknown, number]> = [
    ["UPDATE_SESSION_POLICY", null, { idleTimeoutSeconds: 360, warningSeconds: 60 }, 240],
    ["REVOKE_SESSION", targetId, { userId: targetId }, 180],
    ["UPDATE_USER", targetId, { status: "active" }, 120],
    ["LOGOUT_ALL", targetId, { sessions: 2 }, 60],
    ["CLEAR_IP_BLOCKS", TEST_NET[0], { removed: 1 }, 30]
  ];

  for (const [action, target, details, minutesAgo] of rows) {
    await query(
      `INSERT INTO admin_audit (admin_user_id, action, target, details, ip_address, created_at)
       VALUES ($1, $2, $3, $4::jsonb, $5, now() - ($6 || ' minutes')::interval)`,
      [adminId, action, target, JSON.stringify(details), TEST_NET[4], String(minutesAgo)]
    );
  }
}

async function seedClientErrors(userId: string): Promise<void> {
  if ((await count("client_error_logs")) > 0) return;

  const rows: Array<[string, string, string]> = [
    ["A RenderFlex overflowed by 12 pixels on the right.", "tenant_home", "android"],
    ["SocketException: Connection refused (OS Error: Connection refused)", "login", "android"],
    ["LateInitializationError: Field 'rooms' has not been initialized.", "owner/rooms", "web"],
    ["FormatException: Unexpected end of input", "tenant/report_concern", "web"],
    ["TypeError: null is not a subtype of type 'String'", "more_screen", "web"]
  ];

  for (const [message, screen, platform] of rows) {
    await query(
      `INSERT INTO client_error_logs
         (user_id, username, platform, app_version, message, stack, screen, extra,
          ip_address, user_agent, created_at)
       VALUES ($1, 'hand2372', $2, '1.0.0', $3, NULL, $4, $5::jsonb, $6, $7,
               now() - (random() * interval '2 days'))`,
      [
        userId,
        platform,
        message,
        screen,
        JSON.stringify({ source: "demo-seed" }),
        TEST_NET[1],
        platform === "android" ? UA.mobile : UA.browser
      ]
    );
  }
}

async function main() {
  const ids: string[] = [];
  for (const user of EXTRA_USERS) ids.push(await ensureUser(user));

  const hand2372 = await query<{ id: string }>(
    "SELECT id FROM users WHERE lower(username) = 'hand2372'"
  );
  const admin = await query<{ id: string }>(
    "SELECT id FROM users WHERE lower(username) = 'tahananadmin'"
  );

  if (!hand2372.rows[0] || !admin.rows[0]) {
    throw new Error("Run scripts/seed-test-accounts.ts first.");
  }

  await seedOtps(hand2372.rows[0].id);
  await seedAdminAudit(admin.rows[0].id, ids[0]!);
  await seedClientErrors(hand2372.rows[0].id);

  const counts = await query(
    `SELECT
       (SELECT count(*)::int FROM users) users,
       (SELECT count(*)::int FROM login_otps) otps,
       (SELECT count(*)::int FROM admin_audit) audit_rows,
       (SELECT count(*)::int FROM client_error_logs) error_rows`
  );
  console.log("Submission extras added. Current counts:", counts.rows[0]);
  await pool.end();
}

main().catch(async (error) => {
  console.error(error);
  await pool.end();
  process.exit(1);
});
