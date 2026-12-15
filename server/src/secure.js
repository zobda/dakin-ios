// Server-side sealing. Keys are Worker secrets (wrangler secret put), 32 bytes as hex:
//   PEPPER     HMAC key for phone hashes, phone codes and PIN verifiers
//   SEAL_KEY   AES-GCM key for phones and key backups at rest

import { bytesToHex, hexToBytes } from "./auth.js";

const enc = new TextEncoder();

function keyBytes(hex, name) {
  const bytes = hexToBytes(hex || "");
  if (!bytes || bytes.length !== 32) throw new Error(`${name} missing`); // a setup fault, never user input
  return bytes;
}

export async function hmacHex(env, text) {
  const key = await crypto.subtle.importKey(
    "raw",
    keyBytes(env.PEPPER, "PEPPER"),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return bytesToHex(new Uint8Array(await crypto.subtle.sign("HMAC", key, enc.encode(text))));
}

async function aesKey(env) {
  return crypto.subtle.importKey("raw", keyBytes(env.SEAL_KEY, "SEAL_KEY"), "AES-GCM", false, ["encrypt", "decrypt"]);
}

const toB64 = (bytes) => btoa(String.fromCharCode(...bytes));
const fromB64 = (text) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0));

// Returns base64 of iv (12 bytes) + ciphertext.
export async function seal(env, bytes) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const box = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv }, await aesKey(env), bytes));
  const out = new Uint8Array(12 + box.length);
  out.set(iv);
  out.set(box, 12);
  return toB64(out);
}

export async function unseal(env, text) {
  const all = fromB64(text);
  const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: all.subarray(0, 12) }, await aesKey(env), all.subarray(12));
  return new Uint8Array(plain);
}

export const sealText = (env, text) => seal(env, enc.encode(text));

// Constant-time comparison of two hex strings of the same length.
export function sameHex(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export { toB64, fromB64 };
