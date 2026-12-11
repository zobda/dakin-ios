// Request signing: the app signs every request with its Session Ed25519 key, so
// the server knows which Session account is calling without passwords or tokens.
//
// Headers:
//   X-Dakin-Key        Ed25519 public key, hex (32 bytes)
//   X-Dakin-Time       Unix seconds when the request was signed
//   X-Dakin-Signature  Ed25519 signature, hex (64 bytes), over:
//                      `${method}\n${path}\n${time}\n${sha256 hex of the body}`
//
// The caller's Session ID is derived from the key (05 + its X25519 form), so a
// caller can never act as another account.

export const MAX_CLOCK_SKEW = 300; // seconds

const P = (1n << 255n) - 19n;

function mod(a) {
  const r = a % P;
  return r >= 0n ? r : r + P;
}

function pow(base, exp) {
  let result = 1n;
  let b = mod(base);
  let e = exp;
  while (e > 0n) {
    if (e & 1n) result = mod(result * b);
    b = mod(b * b);
    e >>= 1n;
  }
  return result;
}

export function hexToBytes(hex) {
  if (typeof hex !== "string" || !/^([0-9a-f]{2})*$/i.test(hex)) return null;
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.substr(i * 2, 2), 16);
  return out;
}

export function bytesToHex(bytes) {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

// Ed25519 public key -> X25519 public key (Montgomery u = (1 + y) / (1 - y)).
export function edToX25519(edKey) {
  let y = 0n;
  for (let i = 31; i >= 0; i--) y = (y << 8n) | BigInt(i === 31 ? edKey[i] & 0x7f : edKey[i]);
  const u = mod((1n + y) * pow(1n - y, P - 2n));
  const out = new Uint8Array(32);
  let v = u;
  for (let i = 0; i < 32; i++) {
    out[i] = Number(v & 0xffn);
    v >>= 8n;
  }
  return out;
}

export function sessionIdForKey(edKey) {
  return "05" + bytesToHex(edToX25519(edKey));
}

export async function sha256Hex(bytes) {
  return bytesToHex(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)));
}

export function signedMessage(method, path, time, bodyHash) {
  return new TextEncoder().encode(`${method}\n${path}\n${time}\n${bodyHash}`);
}

// Returns { sessionId, body } for a correctly signed, fresh request, or null.
export async function authenticate(request, now) {
  const key = hexToBytes(request.headers.get("X-Dakin-Key") || "");
  const signature = hexToBytes(request.headers.get("X-Dakin-Signature") || "");
  const time = Number(request.headers.get("X-Dakin-Time"));
  if (!key || key.length !== 32 || !signature || signature.length !== 64) return null;
  if (!Number.isInteger(time) || Math.abs(now - time) > MAX_CLOCK_SKEW) return null;

  const body = new Uint8Array(await request.arrayBuffer());
  const url = new URL(request.url);
  const message = signedMessage(request.method, url.pathname + url.search, time, await sha256Hex(body));
  try {
    const publicKey = await crypto.subtle.importKey("raw", key, { name: "Ed25519" }, false, ["verify"]);
    if (!(await crypto.subtle.verify({ name: "Ed25519" }, publicKey, signature, message))) return null;
  } catch {
    return null;
  }
  return { sessionId: sessionIdForKey(key), body };
}
