// Run with: node --test server/test
// D1 is stood in for by node:sqlite with the same schema.

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign } from "node:crypto";
import { handle, LIMITS } from "../src/index.js";
import { bytesToHex, edToX25519, sha256Hex, signedMessage } from "../src/auth.js";
import { isSpecial } from "../src/numbers.js";

const SCHEMA = readFileSync(new URL("../schema.sql", import.meta.url), "utf8");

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

test("random offer: six plain numbers, the same set when asked again", async () => {
  const env = { DB: d1() };
  const a = account();
  const first = await call(env, a, "POST", "/v1/numbers/offer");
  assert.equal(first.status, 200);
  assert.equal(first.data.numbers.length, 6);
  assert.equal(first.data.price, 1500);
  for (const n of first.data.numbers) assert.ok(/^[1-9]\d{5}$/.test(n) && !isSpecial(n));
  const again = await call(env, a, "POST", "/v1/numbers/offer");
  assert.deepEqual(again.data.numbers, first.data.numbers);
});

test("claiming: only from your own offer, once, then lookup finds you", async () => {
  const env = { DB: d1() };
  const a = account();
  const b = account();
  const offerA = await call(env, a, "POST", "/v1/numbers/offer");
  const pick = offerA.data.numbers[2];

  const stolen = await call(env, b, "POST", "/v1/numbers/claim", { number: pick, kind: "random" });
  assert.equal(stolen.status, 409);

  const mine = await call(env, a, "POST", "/v1/numbers/claim", { number: pick, kind: "random" });
  assert.deepEqual(mine.data, { number: pick, kind: "random" });
  // The other offered numbers are released.
  const left = env.DB.raw.prepare("SELECT COUNT(*) AS c FROM numbers").get().c;
  assert.equal(left, 1);

  const twice = await call(env, a, "POST", "/v1/numbers/claim", { number: offerA.data.numbers[3], kind: "random" });
  assert.equal(twice.status, 409);

  const me = await call(env, a, "GET", "/v1/me");
  assert.equal(me.data.number, pick);
  const found = await call(env, b, "GET", `/v1/lookup?number=${pick}`);
  assert.equal(found.data.sessionId, "05" + bytesToHex(edToX25519(a.raw)));

  // Price recorded by the server, as a test purchase.
  const purchase = env.DB.raw.prepare("SELECT amount_halalas, status FROM purchases").get();
  assert.deepEqual({ ...purchase }, { amount_halalas: 1500, status: "test" });
});

test("special numbers: check and claim any free number, never a taken one", async () => {
  const env = { DB: d1() };
  const a = account();
  const b = account();
  assert.equal((await call(env, a, "GET", "/v1/numbers/check?number=777777")).data.available, true);
  assert.equal((await call(env, a, "POST", "/v1/numbers/claim", { number: "777777", kind: "special" })).status, 200);
  assert.equal((await call(env, b, "GET", "/v1/numbers/check?number=777777")).data.available, false);
  assert.equal((await call(env, b, "POST", "/v1/numbers/claim", { number: "777777", kind: "special" })).status, 409);
});

test("bad input gets short generic errors", async () => {
  const env = { DB: d1() };
  const a = account();
  for (const n of ["12345", "012345", "abcdef", "1234567"]) {
    assert.deepEqual((await call(env, a, "GET", `/v1/lookup?number=${n}`)).data, { error: "invalid" });
  }
  assert.equal((await call(env, a, "GET", "/v1/lookup?number=555555")).status, 404);
  assert.equal((await call(env, a, "POST", "/v1/numbers/claim", { number: "123456", kind: "gold" })).status, 400);
});

test("unsigned, tampered or stale requests are refused and logged", async () => {
  const env = { DB: d1() };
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
  const env = { DB: d1() };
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
