// Run with: node --test server/test
// D1 is stood in for by node:sqlite with the same schema.

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { readdirSync } from "node:fs";
import { createHash, createPrivateKey, createPublicKey, generateKeyPairSync, randomBytes, sign } from "node:crypto";
import { FIXED_CODE, handle, LIMITS } from "../src/index.js";
import { bytesToHex, edToX25519, sha256Hex, signedMessage } from "../src/auth.js";
import { isSpecial } from "../src/numbers.js";

const MIGRATIONS = new URL("../migrations/", import.meta.url);
const SCHEMA = readdirSync(MIGRATIONS)
  .sort()
  .map((name) => readFileSync(new URL(name, MIGRATIONS), "utf8"))
  .join("\n");

// Minimal D1 shim: prepare().bind().run/first/all
function d1() {
  const db = new DatabaseSync(":memory:");
  db.exec(SCHEMA);
  return {
    raw: db,
    prepare(sql) {
      let args = [];
      const stmt = {
        bind: (...a) => ((args = a), stmt),
        run: async () => ({ meta: { changes: Number(db.prepare(sql).run(...args).changes) } }),
        first: async () => db.prepare(sql).get(...args) ?? null,
        all: async () => ({ results: db.prepare(sql).all(...args) }),
      };
      return stmt;
    },
  };
}

function server() {
  return {
    DB: d1(),
    PEPPER: randomBytes(32).toString("hex"),
    SEAL_KEY: randomBytes(32).toString("hex"),
    OTP_MODE: "fixed",
    PAYMENT_MODE: "test",
    EMAIL_DOMAIN: "example.test",
  };
}

function account() {
  const { privateKey, publicKey } = generateKeyPairSync("ed25519");
  const raw = publicKey.export({ format: "der", type: "spki" }).subarray(-32);
  return { privateKey, raw: new Uint8Array(raw) };
}

const NOW = 1_800_000_000;

async function call(env, who, method, path, body, { now = NOW, time = now, ip = "1.2.3.4" } = {}) {
  const bytes = new TextEncoder().encode(body ? JSON.stringify(body) : "");
  const message = signedMessage(method, path, time, await sha256Hex(bytes));
  const signature = sign(null, message, who.privateKey);
  const request = new Request(`https://api.test${path}`, {
    method,
    body: method === "GET" ? undefined : bytes,
    headers: {
      "X-Dakin-Key": bytesToHex(who.raw),
      "X-Dakin-Time": String(time),
      "X-Dakin-Signature": bytesToHex(signature),
      "CF-Connecting-IP": ip,
    },
  });
  const response = await handle(request, env, now);
  return { status: response.status, data: await response.json() };
}

test("the Session ID comes from the signing key (matches libsodium's conversion)", () => {
  const { privateKey, raw } = account();
  // X25519 secret = clamped first half of SHA-512(seed); its public key must match our conversion.
  const seed = privateKey.export({ format: "der", type: "pkcs8" }).subarray(-32);
  const h = createHash("sha512").update(seed).digest().subarray(0, 32);
  h[0] &= 248;
  h[31] &= 127;
  h[31] |= 64;
  const x = createPrivateKey({ key: { kty: "OKP", crv: "X25519", d: h.toString("base64url"), x: "" }, format: "jwk" });
  const expected = createPublicKey(x).export({ format: "jwk" }).x;
  assert.equal(Buffer.from(edToX25519(raw)).toString("base64url"), expected);
});

const PHONE = "+966500000001";
const pin = () => ({ verifier: randomBytes(32).toString("hex"), box: randomBytes(44).toString("base64") });

async function verifiedCaller(env, phone = PHONE) {
  const who = account();
  assert.equal((await call(env, who, "POST", "/v1/phone/send", { phone })).status, 200);
  assert.equal((await call(env, who, "POST", "/v1/phone/verify", { code: FIXED_CODE })).status, 200);
  return who;
}

async function signUp(env, phone = PHONE) {
  const who = await verifiedCaller(env, phone);
  const offer = await call(env, who, "POST", "/v1/numbers/offer", { hint: "ahmed" });
  const number = offer.data.numbers[0];
  const bought = await call(env, who, "POST", "/v1/purchase", {
    plan: "random",
    number,
    email: offer.data.email,
    payment: { kind: "test" },
  });
  assert.equal(bought.status, 200);
  const secret = pin();
  assert.equal((await call(env, who, "POST", "/v1/pin", secret)).status, 200);
  return { who, number, email: offer.data.email, secret };
}

test("phone code: wrong codes count, the fifth ends the check, and nothing is offered before it", async () => {
  const env = server();
  const a = account();
  assert.equal((await call(env, a, "POST", "/v1/numbers/offer")).status, 403);
  await call(env, a, "POST", "/v1/phone/send", { phone: PHONE });
  for (let i = 0; i < 4; i++) {
    assert.deepEqual((await call(env, a, "POST", "/v1/phone/verify", { code: "000000" })).data, { error: "wrong_code" });
  }
  assert.deepEqual((await call(env, a, "POST", "/v1/phone/verify", { code: "000000" })).data, { error: "expired" });
  // Even the right code is refused once the check has ended.
  assert.equal((await call(env, a, "POST", "/v1/phone/verify", { code: FIXED_CODE })).status, 400);
  // The phone is stored sealed, never as written.
  const row = env.DB.raw.prepare("SELECT phone_enc, phone_hash FROM phone_checks").get();
  assert.ok(!row.phone_enc.includes("966") && !row.phone_hash.includes("966"));
});

test("phone codes are limited per phone, whoever asks", async () => {
  const env = server();
  const statuses = [];
  for (let i = 0; i <= LIMITS.phone_per_number; i++) {
    statuses.push((await call(env, account(), "POST", "/v1/phone/send", { phone: PHONE })).status);
  }
  assert.equal(statuses.at(-1), 429);
});

test("random plan: six numbers and an email with digits, the same set when asked again", async () => {
  const env = server();
  const a = await verifiedCaller(env);
  const first = await call(env, a, "POST", "/v1/numbers/offer", { hint: "ahmed" });
  assert.equal(first.status, 200);
  assert.equal(first.data.numbers.length, 6);
  assert.equal(first.data.price, 1500);
  assert.match(first.data.email, /^ahmed[0-9]{4}$/);
  for (const n of first.data.numbers) assert.ok(/^[1-9]\d{5}$/.test(n) && !isSpecial(n));
  const again = await call(env, a, "POST", "/v1/numbers/offer", { hint: "other" });
  assert.deepEqual(again.data, first.data);
});

test("purchase: only your own offer, test payment only, then the number is yours", async () => {
  const env = server();
  const a = await verifiedCaller(env);
  const b = await verifiedCaller(env, "+966500000002");
  const offerA = await call(env, a, "POST", "/v1/numbers/offer");
  const pick = offerA.data.numbers[2];
  const order = { plan: "random", number: pick, email: offerA.data.email, payment: { kind: "test" } };

  assert.equal((await call(env, b, "POST", "/v1/purchase", order)).status, 409);
  assert.equal((await call(env, a, "POST", "/v1/purchase", { ...order, payment: { kind: "apple" } })).status, 402);
  assert.equal((await call(env, a, "POST", "/v1/purchase", { ...order, payment: { kind: "test" }, price: 0 })).status, 200);
  assert.equal((await call(env, a, "POST", "/v1/purchase", order)).status, 409);

  // The other offered numbers are released, and the price is the server's.
  assert.equal(env.DB.raw.prepare("SELECT COUNT(*) AS c FROM numbers").get().c, 1);
  const purchase = env.DB.raw.prepare("SELECT amount_halalas, status FROM purchases").get();
  assert.deepEqual({ ...purchase }, { amount_halalas: 1500, status: "test" });

  const me = await call(env, a, "GET", "/v1/me");
  assert.deepEqual(me.data, { number: pick, email: offerA.data.email, domain: "example.test" });
  const found = await call(env, b, "GET", `/v1/lookup?number=${pick}`);
  assert.equal(found.data.sessionId, "05" + bytesToHex(edToX25519(a.raw)));
});

test("special plan: any free number and a letters-only email, checked first", async () => {
  const env = server();
  const a = await verifiedCaller(env);
  const b = await verifiedCaller(env, "+966500000002");
  assert.equal((await call(env, a, "GET", "/v1/numbers/check?number=777777")).data.available, true);
  assert.equal((await call(env, a, "GET", "/v1/emails/check?address=ahmed")).data.available, true);
  assert.equal((await call(env, a, "GET", "/v1/emails/check?address=ahmed1")).status, 400);
  assert.equal((await call(env, a, "GET", "/v1/emails/check?address=admin")).status, 400);
  const order = { plan: "special", number: "777777", email: "ahmed", payment: { kind: "test" } };
  assert.equal((await call(env, a, "POST", "/v1/purchase", order)).status, 200);
  assert.equal((await call(env, b, "GET", "/v1/numbers/check?number=777777")).data.available, false);
  assert.equal((await call(env, b, "GET", "/v1/emails/check?address=ahmed")).data.available, false);
  assert.equal((await call(env, b, "POST", "/v1/purchase", { ...order, number: "888888" })).status, 409);
  // The failed order left nothing behind.
  assert.equal((await call(env, b, "GET", "/v1/numbers/check?number=888888")).data.available, true);
});

test("PIN: set once after paying, and the server keeps neither the PIN verifier nor the backup as sent", async () => {
  const env = server();
  const a = account();
  assert.equal((await call(env, a, "POST", "/v1/pin", pin())).status, 409);
  const { who, secret } = await signUp(env);
  assert.equal((await call(env, who, "POST", "/v1/pin", pin())).status, 409);
  const row = env.DB.raw.prepare("SELECT pin_hash, seed_box FROM accounts").get();
  assert.notEqual(row.pin_hash, secret.verifier);
  assert.notEqual(row.seed_box, secret.box);
});

test("login from a new phone: number + PIN returns the backup; wrong PINs lock the number", async () => {
  const env = server();
  const { number, email, secret } = await signUp(env);
  const phone2 = account();
  const ok = await call(env, phone2, "POST", "/v1/login", { number, verifier: secret.verifier });
  assert.deepEqual(ok.data, { box: secret.box, number, email, domain: "example.test" });

  const unknown = await call(env, phone2, "POST", "/v1/login", { number: "482917", verifier: secret.verifier });
  const wrong = await call(env, phone2, "POST", "/v1/login", { number, verifier: pin().verifier });
  assert.deepEqual(unknown.data, wrong.data); // no hint whether the number exists

  for (let i = 2; i <= 5; i++) await call(env, phone2, "POST", "/v1/login", { number, verifier: pin().verifier });
  assert.equal((await call(env, phone2, "POST", "/v1/login", { number, verifier: secret.verifier })).status, 423);
  assert.equal(env.DB.raw.prepare("SELECT COUNT(*) AS c FROM audit_log WHERE suspicious = 1").get().c, 1);
  // After the lock time the right PIN works again.
  const later = await call(env, phone2, "POST", "/v1/login", { number, verifier: secret.verifier }, { now: NOW + 16 * 60 });
  assert.equal(later.status, 200);
});

test("forgotten PIN: a phone code moves the number to a new key with a new PIN", async () => {
  const env = server();
  const { who, number, email } = await signUp(env);
  const fresh = account();
  assert.equal((await call(env, fresh, "POST", "/v1/recover/complete", { number, ...pin() })).status, 403);
  // Same answer for a number that doesn't exist.
  assert.deepEqual((await call(env, fresh, "POST", "/v1/recover/send", { number: "482917" })).data, { sent: true });
  assert.deepEqual((await call(env, fresh, "POST", "/v1/recover/send", { number })).data, { sent: true });
  assert.equal((await call(env, fresh, "POST", "/v1/recover/verify", { number, code: FIXED_CODE })).status, 200);
  const next = pin();
  const moved = await call(env, fresh, "POST", "/v1/recover/complete", { number, ...next });
  assert.deepEqual(moved.data, { number, email, domain: "example.test" });

  const found = await call(env, who, "GET", `/v1/lookup?number=${number}`);
  assert.equal(found.data.sessionId, "05" + bytesToHex(edToX25519(fresh.raw)));
  assert.deepEqual((await call(env, who, "GET", "/v1/me")).data.number, null);
  const relog = await call(env, account(), "POST", "/v1/login", { number, verifier: next.verifier });
  assert.equal(relog.data.box, next.box);
});

test("bad input gets short generic errors", async () => {
  const env = server();
  const a = account();
  for (const n of ["12345", "012345", "abcdef", "1234567"]) {
    assert.deepEqual((await call(env, a, "GET", `/v1/lookup?number=${n}`)).data, { error: "invalid" });
  }
  assert.equal((await call(env, a, "GET", "/v1/lookup?number=555555")).status, 404);
  assert.equal((await call(env, a, "POST", "/v1/purchase", { plan: "gold", number: "123456" })).status, 400);
  assert.equal((await call(env, a, "POST", "/v1/phone/send", { phone: "0500000000" })).status, 400);
});

test("unsigned, tampered or stale requests are refused and logged", async () => {
  const env = server();
  const a = account();
  const stale = await call(env, a, "GET", "/v1/me", null, { time: NOW - 1000 });
  assert.equal(stale.status, 401);

  const bytes = new TextEncoder().encode("");
  const message = signedMessage("GET", "/v1/me", NOW, await sha256Hex(bytes));
  const signature = bytesToHex(sign(null, message, a.privateKey));
  const other = account();
  const forged = await handle(
    new Request("https://api.test/v1/me", {
      headers: { "X-Dakin-Key": bytesToHex(other.raw), "X-Dakin-Time": String(NOW), "X-Dakin-Signature": signature },
    }),
    env,
    NOW,
  );
  assert.equal(forged.status, 401);
  const logged = env.DB.raw.prepare("SELECT COUNT(*) AS c FROM audit_log WHERE suspicious = 1").get().c;
  assert.equal(logged, 2);
});

test("rate limits per caller, with a suspicious log entry", async () => {
  const env = server();
  const a = account();
  const statuses = [];
  for (let i = 0; i <= LIMITS.lookup; i++) statuses.push((await call(env, a, "GET", "/v1/lookup?number=555555")).status);
  assert.equal(statuses.at(-1), 429);
  assert.ok(statuses.slice(0, -1).every((s) => s === 404));
  const row = env.DB.raw.prepare("SELECT action FROM audit_log WHERE suspicious = 1").get();
  assert.equal(row.action, "rate_limited");
});

test("special-looking numbers are kept out of random offers", () => {
  for (const n of ["111111", "123456", "987654", "123123", "123321", "121212", "555123", "700007"]) {
    assert.ok(isSpecial(n), n);
  }
  for (const n of ["482917", "305861", "714263"]) assert.ok(!isSpecial(n), n);
});
