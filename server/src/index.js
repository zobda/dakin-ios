// Dakin server on Cloudflare Workers + D1.
// Every route checks the signed caller first and only touches that caller's data.
// Errors to the app are short codes with no internal details.

import { authenticate } from "./auth.js";
import { OFFER_MINUTES, OFFER_SIZE, PRICES, isSpecial, isValidNumber, randomCandidate } from "./numbers.js";

// Per caller, per hour. Lookups are limited to stop anyone listing every member.
export const LIMITS = { offer: 5, check: 60, claim: 10, lookup: 60, ip: 600 };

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

async function ownedNumber(env, sessionId) {
  return env.DB.prepare("SELECT number, kind FROM numbers WHERE session_id = ? AND status = 'taken'")
    .bind(sessionId)
    .first();
}

async function releaseExpired(env, now) {
  await env.DB.prepare("DELETE FROM numbers WHERE status = 'reserved' AND reserved_until <= ?").bind(now).run();
}

// One set of random numbers per caller: asking again returns the same set until it expires.
async function offer(env, me, now) {
  if (await ownedNumber(env, me)) return fail(409, "has_number");
  await releaseExpired(env, now);
  const held = await env.DB.prepare(
    "SELECT number FROM numbers WHERE session_id = ? AND status = 'reserved' AND kind = 'random' ORDER BY created_at, number",
  )
    .bind(me)
    .all();
  if (held.results.length > 0) {
    return json(200, { numbers: held.results.map((r) => r.number), price: PRICES.random });
  }

  const numbers = [];
  for (let tries = 0; numbers.length < OFFER_SIZE && tries < 200; tries++) {
    const n = randomCandidate();
    if (isSpecial(n) || numbers.includes(n)) continue;
    const inserted = await env.DB.prepare(
      "INSERT OR IGNORE INTO numbers (number, session_id, status, kind, reserved_until, created_at) VALUES (?, ?, 'reserved', 'random', ?, ?)",
    )
      .bind(n, me, now + OFFER_MINUTES * 60, now + numbers.length)
      .run();
    if (inserted.meta.changes === 1) numbers.push(n);
  }
  if (numbers.length < OFFER_SIZE) return fail(503, "unavailable");
  return json(200, { numbers, price: PRICES.random });
}

async function check(env, number, now) {
  if (!isValidNumber(number)) return fail(400, "invalid");
  await releaseExpired(env, now);
  const row = await env.DB.prepare("SELECT 1 FROM numbers WHERE number = ?").bind(number).first();
  return json(200, { number, available: !row, price: PRICES.special });
}

async function claim(env, me, body, now, ip) {
  let input;
  try {
    input = JSON.parse(new TextDecoder().decode(body));
  } catch {
    return fail(400, "invalid");
  }
  const number = input && input.number;
  const kind = input && input.kind;
  if (!isValidNumber(number) || (kind !== "random" && kind !== "special")) return fail(400, "invalid");
  if (await ownedNumber(env, me)) return fail(409, "has_number");
  await releaseExpired(env, now);

  if (kind === "random") {
    // Only a number from this caller's own offer.
    const taken = await env.DB.prepare(
      "UPDATE numbers SET status = 'taken', reserved_until = NULL WHERE number = ? AND session_id = ? AND status = 'reserved' AND kind = 'random'",
    )
      .bind(number, me)
      .run();
    if (taken.meta.changes !== 1) return fail(409, "unavailable");
    await env.DB.prepare("DELETE FROM numbers WHERE session_id = ? AND status = 'reserved'").bind(me).run();
  } else {
    const taken = await env.DB.prepare(
      "INSERT OR IGNORE INTO numbers (number, session_id, status, kind, reserved_until, created_at) VALUES (?, ?, 'taken', 'special', NULL, ?)",
    )
      .bind(number, me, now)
      .run();
    if (taken.meta.changes !== 1) return fail(409, "unavailable");
    await env.DB.prepare("DELETE FROM numbers WHERE session_id = ? AND status = 'reserved'").bind(me).run();
  }

  await env.DB.prepare("INSERT OR IGNORE INTO accounts (session_id, created_at) VALUES (?, ?)").bind(me, now).run();
  // Part one has no real payment: the purchase is recorded as a test with the server's price.
  await env.DB.prepare(
    "INSERT INTO purchases (session_id, item, amount_halalas, status, created_at) VALUES (?, ?, ?, 'test', ?)",
  )
    .bind(me, `number:${number}`, PRICES[kind], now)
    .run();
  await log(env, now, me, "number_claimed", `${kind}:${number}`, ip);
  return json(200, { number, kind });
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
    const limited = async (name) => {
      if (await allow(env, `${name}:${me}`, LIMITS[name], now)) return false;
      await log(env, now, me, "rate_limited", name, ip, true);
      return true;
    };

    switch (route) {
      case "GET /v1/me": {
        const owned = await ownedNumber(env, me);
        return json(200, { number: owned ? owned.number : null });
      }
      case "POST /v1/numbers/offer":
        return (await limited("offer")) ? fail(429, "limit") : offer(env, me, now);
      case "GET /v1/numbers/check":
        return (await limited("check")) ? fail(429, "limit") : check(env, url.searchParams.get("number"), now);
      case "POST /v1/numbers/claim":
        return (await limited("claim")) ? fail(429, "limit") : claim(env, me, auth.body, now, ip);
      case "GET /v1/lookup":
        return (await limited("lookup")) ? fail(429, "limit") : lookup(env, url.searchParams.get("number"));
      default:
        return fail(404, "not_found");
    }
  } catch (error) {
    console.error("request failed", route, error && error.message); // no request data in logs
    return fail(500, "failed");
  }
}

export default { fetch: (request, env) => handle(request, env) };
