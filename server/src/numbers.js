// Six-digit Dakin numbers: random offers, special picks, claiming and lookup.

export const OFFER_SIZE = 6; // one suggested number and five alternatives
export const OFFER_MINUTES = 15;

// Prices in halalas, worked out here and never taken from the app.
// Random number with the email: 15 SAR. Special number: price not set yet ([السعر]).
export const PRICES = { random: 1500, special: null };

export function isValidNumber(value) {
  return typeof value === "string" && /^[1-9][0-9]{5}$/.test(value);
}

// Numbers that look memorable are kept for the special store and never offered at random.
export function isSpecial(n) {
  const d = n.split("").map(Number);
  const counts = {};
  for (const x of d) counts[x] = (counts[x] || 0) + 1;
  if (Math.max(...Object.values(counts)) >= 4) return true; // 111123, 707077
  if (Object.keys(counts).length <= 2) return true; // 121212, 112211
  let up = true;
  let down = true;
  for (let i = 1; i < 6; i++) {
    if (d[i] !== (d[i - 1] + 1) % 10) up = false;
    if (d[i] !== (d[i - 1] + 9) % 10) down = false;
  }
  if (up || down) return true; // 123456, 987654
  if (n.slice(0, 3) === n.slice(3)) return true; // 123123
  if (n === n.split("").reverse().join("")) return true; // 123321
  if (/(\d)\1\1/.test(n)) return true; // 555123
  return false;
}

export function randomCandidate() {
  const buf = new Uint32Array(1);
  crypto.getRandomValues(buf);
  return String(100000 + (buf[0] % 900000));
}
