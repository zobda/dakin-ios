-- Dakin server (Cloudflare D1). Messages never pass through here: this only maps
-- six-digit numbers to Session accounts, plus limits and the security log.
-- Every change after launch is a new migration file that keeps existing data.

CREATE TABLE IF NOT EXISTS accounts (
  session_id TEXT PRIMARY KEY,           -- 05 + X25519 public key (hex)
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS numbers (
  number TEXT PRIMARY KEY,               -- six digits, 100000-999999
  session_id TEXT,                       -- owner once taken, or who holds the reservation
  status TEXT NOT NULL CHECK (status IN ('reserved', 'taken')),
  kind TEXT NOT NULL CHECK (kind IN ('random', 'special')),
  reserved_until INTEGER,                -- for reservations only
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS numbers_owner ON numbers (session_id, status);

CREATE TABLE IF NOT EXISTS purchases (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  session_id TEXT NOT NULL,
  item TEXT NOT NULL,                    -- e.g. number:123456
  amount_halalas INTEGER,                -- worked out on the server, never sent by the app
  currency TEXT NOT NULL DEFAULT 'SAR',
  status TEXT NOT NULL,                  -- 'test' in part one (no real payment)
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS rate_limits (
  key TEXT NOT NULL,
  window_start INTEGER NOT NULL,
  count INTEGER NOT NULL,
  PRIMARY KEY (key, window_start)
);

CREATE TABLE IF NOT EXISTS audit_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  at INTEGER NOT NULL,
  session_id TEXT,
  action TEXT NOT NULL,
  detail TEXT,
  ip TEXT,
  suspicious INTEGER NOT NULL DEFAULT 0  -- shown as an alert in the admin panel (part two)
);
CREATE INDEX IF NOT EXISTS audit_suspicious ON audit_log (suspicious, at);
