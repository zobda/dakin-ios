// Dakin email addresses (the part before @). Random ones end in digits; special ones are letters only.

const RESERVED = new Set([
  "admin", "administrator", "support", "help", "info", "contact", "billing", "security", "abuse",
  "postmaster", "hostmaster", "webmaster", "noreply", "root", "system", "dakin", "team", "store",
  "orders", "mail", "email", "official", "staff", "news",
]);

export function isValidSpecialEmail(value) {
  return typeof value === "string" && /^[a-z]{3,20}$/.test(value) && !RESERVED.has(value);
}

// The app may send the Latin letters of the member's name as a hint; anything else becomes "dakin".
export function randomEmail(hint) {
  const base = typeof hint === "string" && /^[a-z]{3,12}$/.test(hint) ? hint : "dakin";
  const buf = new Uint32Array(1);
  crypto.getRandomValues(buf);
  return base + String(1000 + (buf[0] % 9000));
}

export function isValidRandomEmail(value) {
  return typeof value === "string" && /^[a-z]{3,12}[0-9]{4}$/.test(value);
}
