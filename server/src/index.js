// Dakin server on Cloudflare Workers + D1.
// Every route checks the signed caller first and only touches that caller's data.
// Errors to the app are short codes with no internal details.

import { authenticate } from "./auth.js";
import { OFFER_MINUTES, OFFER_SIZE, PRICES, isSpecial, isValidNumber, randomCandidate } from "./numbers.js";
import { isValidRandomEmail, isValidSpecialEmail, randomEmail } from "./emails.js";
import { fromB64, hmacHex, sameHex, seal, sealText, toB64, unseal } from "./secure.js";

// Per caller (signing key) per hour; phone codes also per phone. Lookups are limited
// to stop anyone listing every member.
export const LIMITS = {
  offer: 5,
  check: 60,
  lookup: 60,
  phone_send: 5,
  phone_per_number: 5,
  phone_verify: 20,
  purchase: 10,
  pin: 10,
  login: 20,
  recover_send: 5,
  recover: 20,
  ip: 600,
};

export const FIXED_CODE = "123456"; // part one only (OTP_MODE = "fixed"): no SMS is sent
const CODE_MINUTES = 10;
const CODE_ATTEMPTS = 5;
const PIN_ATTEMPTS = 5;
const PIN_LOCK_MINUTES = 15;
const RECOVER_MINUTES = 15;

const json = (status, data) =>
  new Response(JSON.stringify(data), { status, headers: { "Content-Type": "application/json" } });
const fail = (status, code) => json(status, { error: code });

async function log(env, now, sessionId, action, detail, ip, suspicious = false) {
  await env.DB.prepare(
    "INSERT INTO audit_log (at, session_id, action, detail, ip, suspicious) VALUES (?, ?, ?, ?, ?, ?)",
  )
    .bind(now, sessionId, action, detail, ip, suspicious ? 1 : 0)
    .run();
}

// Fixed one-hour windows. Returns false once the key is over its limit.
async function allow(env, key, limit, now) {
  const window = now - (now % 3600);
  const row = await env.DB.prepare(
    "INSERT INTO rate_limits (key, window_start, count) VALUES (?, ?, 1) " +
      "ON CONFLICT (key, window_start) DO UPDATE SET count = count + 1 RETURNING count",
  )
    .bind(key, window)
    .first();
  return row.count <= limit;
}

function parse(body) {
  try {
    const value = JSON.parse(new TextDecoder().decode(body));
    return value && typeof value === "object" ? value : {};
  } catch {
    return {};
  }
}

const isPhone = (v) => typeof v === "string" && /^\+[1-9][0-9]{7,14}$/.test(v);
const isCode = (v) => typeof v === "string" && /^[0-9]{6}$/.test(v);
const isVerifier = (v) => typeof v === "string" && /^[0-9a-f]{64}$/.test(v);
// The app's PIN-sealed key backup: base64 of a 16-byte seed plus AES-GCM overhead, so small.
const isBox = (v) => typeof v === "string" && v.length <= 200 && /^[A-Za-z0-9+/]+={0,2}$/.test(v);

async function ownedNumber(env, sessionId) {
  return env.DB.prepare("SELECT number, kind FROM numbers WHERE session_id = ? AND status = 'taken'")
    .bind(sessionId)
    .first();
}

async function ownedEmail(env, sessionId) {
  return env.DB.prepare("SELECT address FROM emails WHERE session_id = ? AND status = 'taken'").bind(sessionId).first();
}

async function releaseExpired(env, now) {
  await env.DB.prepare("DELETE FROM numbers WHERE status = 'reserved' AND reserved_until <= ?").bind(now).run();
  await env.DB.prepare("DELETE FROM emails WHERE status = 'reserved' AND reserved_until <= ?").bind(now).run();
}

async function verifiedSignup(env, me, now) {
  return env.DB.prepare(
    "SELECT phone_hash, phone_enc FROM phone_checks WHERE session_id = ? AND purpose = 'signup' AND verified_at > ?",
  )
    .bind(me, now - 24 * 3600)
    .first();
}

// MARK: - Phone codes

async function sendCode(env, me, purpose, phoneHash, phoneEnc, now) {
  if (env.OTP_MODE !== "fixed") return fail(503, "unavailable"); // no SMS provider yet
  await env.DB.prepare(
    "INSERT INTO phone_checks (session_id, purpose, phone_hash, phone_enc, code_hash, attempts, expires_at, verified_at) " +
      "VALUES (?, ?, ?, ?, ?, 0, ?, NULL) ON CONFLICT (session_id) DO UPDATE SET purpose = excluded.purpose, " +
      "phone_hash = excluded.phone_hash, phone_enc = excluded.phone_enc, code_hash = excluded.code_hash, " +
      "attempts = 0, expires_at = excluded.expires_at, verified_at = NULL",
  )
    .bind(me, purpose, phoneHash, phoneEnc, await hmacHex(env, `code:${me}:${FIXED_CODE}`), now + CODE_MINUTES * 60)
    .run();
  return json(200, { sent: true });
}

async function phoneSend(env, me, input, now, ip) {
  if (!isPhone(input.phone)) return fail(400, "invalid");
  const phoneHash = await hmacHex(env, `phone:${input.phone}`);
  if (!(await allow(env, `phone:${phoneHash}`, LIMITS.phone_per_number, now))) {
    await log(env, now, me, "rate_limited", "phone_per_number", ip, true);
    return fail(429, "limit");
  }
  return sendCode(env, me, "signup", phoneHash, await sealText(env, input.phone), now);
}

// Checks a code for the caller's pending phone check. Too many wrong codes ends the check.
async function verifyCode(env, me, purpose, code, now, ip) {
  if (!isCode(code)) return fail(400, "invalid");
  const row = await env.DB.prepare("SELECT * FROM phone_checks WHERE session_id = ? AND purpose = ?")
    .bind(me, purpose)
    .first();
  if (!row || row.expires_at <= now || row.attempts >= CODE_ATTEMPTS) return fail(400, "expired");
  if (!sameHex(row.code_hash, await hmacHex(env, `code:${me}:${code}`))) {
    await env.DB.prepare("UPDATE phone_checks SET attempts = attempts + 1 WHERE session_id = ?").bind(me).run();
    const last = row.attempts + 1 >= CODE_ATTEMPTS;
    await log(env, now, me, "code_failed", purpose.split(":")[0], ip, last);
    return fail(400, last ? "expired" : "wrong_code");
  }
  await env.DB.prepare("UPDATE phone_checks SET verified_at = ? WHERE session_id = ?").bind(now, me).run();
  return json(200, { verified: true });
}

// MARK: - Numbers and emails

async function reserveRandomEmail(env, me, hint, until, now) {
  const held = await env.DB.prepare(
    "SELECT address FROM emails WHERE session_id = ? AND status = 'reserved' AND kind = 'random'",
  )
    .bind(me)
    .first();
  if (held) return held.address;
  for (let tries = 0; tries < 20; tries++) {
    const address = randomEmail(hint);
    const inserted = await env.DB.prepare(
      "INSERT OR IGNORE INTO emails (address, session_id, status, kind, reserved_until, created_at) VALUES (?, ?, 'reserved', 'random', ?, ?)",
    )
      .bind(address, me, until, now)
      .run();
    if (inserted.meta.changes === 1) return address;
  }
  return null;
}

// One set of random numbers (and one random email) per caller: asking again returns the same set.
async function offer(env, me, input, now) {
  if (await ownedNumber(env, me)) return fail(409, "has_number");
  if (!(await verifiedSignup(env, me, now))) return fail(403, "phone");
  await releaseExpired(env, now);
  const until = now + OFFER_MINUTES * 60;

  const email = await reserveRandomEmail(env, me, input.hint, until, now);
  if (!email) return fail(503, "unavailable");

  const held = await env.DB.prepare(
    "SELECT number FROM numbers WHERE session_id = ? AND status = 'reserved' AND kind = 'random' ORDER BY created_at, number",
  )
    .bind(me)
    .all();
  const numbers = held.results.map((r) => r.number);
  for (let tries = 0; numbers.length < OFFER_SIZE && tries < 200; tries++) {
    const n = randomCandidate();
    if (isSpecial(n) || numbers.includes(n)) continue;
    const inserted = await env.DB.prepare(
      "INSERT OR IGNORE INTO numbers (number, session_id, status, kind, reserved_until, created_at) VALUES (?, ?, 'reserved', 'random', ?, ?)",
    )
      .bind(n, me, until, now + numbers.length)
      .run();
    if (inserted.meta.changes === 1) numbers.push(n);
  }
  if (numbers.length < OFFER_SIZE) return fail(503, "unavailable");
  return json(200, { numbers, email, domain: env.EMAIL_DOMAIN, price: PRICES.random });
}

async function check(env, number, now) {
  if (!isValidNumber(number)) return fail(400, "invalid");
  await releaseExpired(env, now);
  const row = await env.DB.prepare("SELECT 1 FROM numbers WHERE number = ?").bind(number).first();
  return json(200, { number, available: !row, price: PRICES.special });
}

async function checkEmail(env, address, now) {
  if (!isValidSpecialEmail(address)) return fail(400, "invalid");
  await releaseExpired(env, now);
  const row = await env.DB.prepare("SELECT 1 FROM emails WHERE address = ?").bind(address).first();
  return json(200, { address, available: !row, domain: env.EMAIL_DOMAIN });
}

// MARK: - Purchase

// The plan's number and email become the caller's once payment is confirmed. The price is
// worked out here. Part one accepts test payments only (PAYMENT_MODE = "test").
async function purchase(env, me, input, now, ip) {
  const { plan, number, email, payment } = input;
  if ((plan !== "random" && plan !== "special") || !isValidNumber(number)) return fail(400, "invalid");
  if (plan === "random" ? !isValidRandomEmail(email) : !isValidSpecialEmail(email)) return fail(400, "invalid");
  if (await ownedNumber(env, me)) return fail(409, "has_number");
  const phone = await verifiedSignup(env, me, now);
  if (!phone) return fail(403, "phone");
  // Apple receipts get checked with Apple here once in-app purchase is set up.
  if (!payment || payment.kind !== "test" || env.PAYMENT_MODE !== "test") return fail(402, "payment");
  await releaseExpired(env, now);

  if (plan === "random") {
    const n = await env.DB.prepare(
      "UPDATE numbers SET status = 'taken', reserved_until = NULL WHERE number = ? AND session_id = ? AND status = 'reserved' AND kind = 'random'",
    )
      .bind(number, me)
      .run();
    if (n.meta.changes !== 1) return fail(409, "unavailable");
    const e = await env.DB.prepare(
      "UPDATE emails SET status = 'taken', reserved_until = NULL WHERE address = ? AND session_id = ? AND status = 'reserved' AND kind = 'random'",
    )
      .bind(email, me)
      .run();
    if (e.meta.changes !== 1) {
      await env.DB.prepare("UPDATE numbers SET status = 'reserved', reserved_until = ? WHERE number = ? AND session_id = ?")
        .bind(now + OFFER_MINUTES * 60, number, me)
        .run();
      return fail(409, "unavailable");
    }
  } else {
    const n = await env.DB.prepare(
      "INSERT OR IGNORE INTO numbers (number, session_id, status, kind, reserved_until, created_at) VALUES (?, ?, 'taken', 'special', NULL, ?)",
    )
      .bind(number, me, now)
      .run();
    if (n.meta.changes !== 1) return fail(409, "unavailable");
    const e = await env.DB.prepare(
      "INSERT OR IGNORE INTO emails (address, session_id, status, kind, reserved_until, created_at) VALUES (?, ?, 'taken', 'special', NULL, ?)",
    )
      .bind(email, me, now)
      .run();
    if (e.meta.changes !== 1) {
      await env.DB.prepare("DELETE FROM numbers WHERE number = ? AND session_id = ?").bind(number, me).run();
      return fail(409, "email_unavailable");
    }
  }
  await env.DB.prepare("DELETE FROM numbers WHERE session_id = ? AND status = 'reserved'").bind(me).run();
  await env.DB.prepare("DELETE FROM emails WHERE session_id = ? AND status = 'reserved'").bind(me).run();

  await env.DB.prepare(
    "INSERT INTO accounts (session_id, created_at, state, phone_hash, phone_enc, plan) VALUES (?, ?, 'paid', ?, ?, ?) " +
      "ON CONFLICT (session_id) DO UPDATE SET state = 'paid', phone_hash = excluded.phone_hash, phone_enc = excluded.phone_enc, plan = excluded.plan",
  )
    .bind(me, now, phone.phone_hash, phone.phone_enc, plan)
    .run();
  await env.DB.prepare(
    "INSERT INTO purchases (session_id, item, amount_halalas, status, created_at) VALUES (?, ?, ?, 'test', ?)",
  )
    .bind(me, `plan:${plan}:${number}:${email}`, PRICES[plan], now)
    .run();
  await env.DB.prepare("DELETE FROM phone_checks WHERE session_id = ?").bind(me).run();
  await log(env, now, me, "plan_bought", `${plan}:${number}`, ip);
  return json(200, { number, email, domain: env.EMAIL_DOMAIN });
}

// MARK: - Sign-in code (PIN)

// The app turns the PIN into a verifier and a key; the key seals the account's backup in the
// app. The server keeps only an HMAC of the verifier, and seals the backup again.
async function setPin(env, me, input, now, ip) {
  if (!isVerifier(input.verifier) || !isBox(input.box)) return fail(400, "invalid");
  const account = await env.DB.prepare("SELECT state FROM accounts WHERE session_id = ?").bind(me).first();
  if (!account || account.state !== "paid") return fail(409, "state"); // changing a PIN is a later feature
  await env.DB.prepare(
    "UPDATE accounts SET pin_hash = ?, seed_box = ?, state = 'active', pin_failures = 0, pin_locked_until = 0 WHERE session_id = ?",
  )
    .bind(await hmacHex(env, `pin:${input.verifier}`), await seal(env, fromB64(input.box)), me)
    .run();
  await log(env, now, me, "pin_set", null, ip);
  return json(200, { ok: true });
}

async function accountForNumber(env, number) {
  return env.DB.prepare(
    "SELECT a.* FROM numbers n JOIN accounts a ON a.session_id = n.session_id WHERE n.number = ? AND n.status = 'taken'",
  )
    .bind(number)
    .first();
}

// Number + PIN from a new phone. Wrong PINs lock the number for a while, doubling each time.
async function login(env, me, input, now, ip) {
  if (!isValidNumber(input.number) || !isVerifier(input.verifier)) return fail(400, "invalid");
  const account = await accountForNumber(env, input.number);
  if (!account || account.state !== "active" || !account.pin_hash) {
    await log(env, now, me, "login_failed", "unknown", ip);
    return fail(401, "wrong");
  }
  if (account.pin_locked_until > now) return json(423, { error: "locked", until: account.pin_locked_until });

  if (!sameHex(account.pin_hash, await hmacHex(env, `pin:${input.verifier}`))) {
    const failures = account.pin_failures + 1;
    const locks = failures >= PIN_ATTEMPTS;
    const until = locks ? now + PIN_LOCK_MINUTES * 60 * 2 ** Math.min(failures - PIN_ATTEMPTS, 6) : 0;
    await env.DB.prepare("UPDATE accounts SET pin_failures = ?, pin_locked_until = ? WHERE session_id = ?")
      .bind(failures, until, account.session_id)
      .run();
    await log(env, now, account.session_id, "login_failed", `pin:${failures}`, ip, locks);
    return locks ? json(423, { error: "locked", until }) : fail(401, "wrong");
  }

  await env.DB.prepare("UPDATE accounts SET pin_failures = 0, pin_locked_until = 0 WHERE session_id = ?")
    .bind(account.session_id)
    .run();
  await log(env, now, account.session_id, "login", null, ip);
  const email = await ownedEmail(env, account.session_id);
  return json(200, {
    box: toB64(await unseal(env, account.seed_box)),
    number: input.number,
    email: email ? email.address : null,
    domain: env.EMAIL_DOMAIN,
  });
}

// MARK: - Forgotten PIN

// Sends a code to the number's registered phone. Always answers the same, so it can't be
// used to find out which numbers exist.
async function recoverSend(env, me, input, now) {
  if (!isValidNumber(input.number)) return fail(400, "invalid");
  const account = await accountForNumber(env, input.number);
  if (!account || !account.phone_hash) return json(200, { sent: true });
  if (!(await allow(env, `phone:${account.phone_hash}`, LIMITS.phone_per_number, now))) return json(200, { sent: true });
  return sendCode(env, me, `recover:${input.number}`, account.phone_hash, account.phone_enc, now);
}

// After the phone code: the number and its email move to the caller's new key with a new PIN.
// Old messages stay with the old key: the server never holds anything that can open them.
async function recoverComplete(env, me, input, now, ip) {
  if (!isValidNumber(input.number) || !isVerifier(input.verifier) || !isBox(input.box)) return fail(400, "invalid");
  const checked = await env.DB.prepare(
    "SELECT verified_at FROM phone_checks WHERE session_id = ? AND purpose = ? AND verified_at > ?",
  )
    .bind(me, `recover:${input.number}`, now - RECOVER_MINUTES * 60)
    .first();
  if (!checked) return fail(403, "phone");
  const old = await accountForNumber(env, input.number);
  if (!old) return fail(403, "phone");
  if (old.session_id === me) return fail(409, "state");
  if (await ownedNumber(env, me)) return fail(409, "has_number");

  await env.DB.prepare(
    "INSERT INTO accounts (session_id, created_at, state, phone_hash, phone_enc, plan, pin_hash, seed_box) VALUES (?, ?, 'active', ?, ?, ?, ?, ?)",
  )
    .bind(
      me,
      now,
      old.phone_hash,
      old.phone_enc,
      old.plan,
      await hmacHex(env, `pin:${input.verifier}`),
      await seal(env, fromB64(input.box)),
    )
    .run();
  await env.DB.prepare("UPDATE numbers SET session_id = ? WHERE session_id = ? AND status = 'taken'")
    .bind(me, old.session_id)
    .run();
  await env.DB.prepare("UPDATE emails SET session_id = ? WHERE session_id = ? AND status = 'taken'")
    .bind(me, old.session_id)
    .run();
  await env.DB.prepare("DELETE FROM accounts WHERE session_id = ?").bind(old.session_id).run();
  await env.DB.prepare("DELETE FROM phone_checks WHERE session_id = ?").bind(me).run();
  await log(env, now, me, "pin_reset", `from:${old.session_id}`, ip);
  const email = await ownedEmail(env, me);
  return json(200, { number: input.number, email: email ? email.address : null, domain: env.EMAIL_DOMAIN });
}

async function lookup(env, number) {
  if (!isValidNumber(number)) return fail(400, "invalid");
  const row = await env.DB.prepare("SELECT session_id FROM numbers WHERE number = ? AND status = 'taken'")
    .bind(number)
    .first();
  if (!row) return fail(404, "not_found");
  return json(200, { number, sessionId: row.session_id });
}

export async function handle(request, env, now = Math.floor(Date.now() / 1000)) {
  const url = new URL(request.url);
  const ip = request.headers.get("CF-Connecting-IP") || "";
  const route = `${request.method} ${url.pathname}`;

  try {
    if (ip && !(await allow(env, `ip:${ip}`, LIMITS.ip, now))) return fail(429, "limit");

    const auth = await authenticate(request, now);
    if (!auth) {
      await log(env, now, null, "bad_signature", route, ip, true);
      return fail(401, "auth");
    }
    const me = auth.sessionId;
    const body = parse(auth.body);
    const limited = async (name) => {
      if (await allow(env, `${name}:${me}`, LIMITS[name], now)) return false;
      await log(env, now, me, "rate_limited", name, ip, true);
      return true;
    };
    const limitedThen = async (name, run) => ((await limited(name)) ? fail(429, "limit") : run());

    switch (route) {
      case "GET /v1/me": {
        const number = await ownedNumber(env, me);
        const email = await ownedEmail(env, me);
        return json(200, {
          number: number ? number.number : null,
          email: email ? email.address : null,
          domain: env.EMAIL_DOMAIN,
        });
      }
      case "POST /v1/phone/send":
        return limitedThen("phone_send", () => phoneSend(env, me, body, now, ip));
      case "POST /v1/phone/verify":
        return limitedThen("phone_verify", () => verifyCode(env, me, "signup", body.code, now, ip));
      case "POST /v1/numbers/offer":
        return limitedThen("offer", () => offer(env, me, body, now));
      case "GET /v1/numbers/check":
        return limitedThen("check", () => check(env, url.searchParams.get("number"), now));
      case "GET /v1/emails/check":
        return limitedThen("check", () => checkEmail(env, url.searchParams.get("address"), now));
      case "POST /v1/purchase":
        return limitedThen("purchase", () => purchase(env, me, body, now, ip));
      case "POST /v1/pin":
        return limitedThen("pin", () => setPin(env, me, body, now, ip));
      case "POST /v1/login":
        return limitedThen("login", () => login(env, me, body, now, ip));
      case "POST /v1/recover/send":
        return limitedThen("recover_send", () => recoverSend(env, me, body, now));
      case "POST /v1/recover/verify":
        if (!isValidNumber(body.number)) return fail(400, "invalid");
        return limitedThen("recover", () => verifyCode(env, me, `recover:${body.number}`, body.code, now, ip));
      case "POST /v1/recover/complete":
        return limitedThen("recover", () => recoverComplete(env, me, body, now, ip));
      case "GET /v1/lookup":
        return limitedThen("lookup", () => lookup(env, url.searchParams.get("number")));
      default:
        return fail(404, "not_found");
    }
  } catch (error) {
    console.error("request failed", route, error && error.message); // no request data in logs
    return fail(500, "failed");
  }
}

export default { fetch: (request, env) => handle(request, env) };
