-- Sign-up with phone check, plan, number + email, payment and a sign-in code (PIN).
-- Adds columns and tables only: nothing existing is changed or removed.

ALTER TABLE accounts ADD COLUMN state TEXT NOT NULL DEFAULT 'active'; -- 'paid' until the PIN is set
ALTER TABLE accounts ADD COLUMN phone_hash TEXT;      -- HMAC of the phone, for limits and lookups
ALTER TABLE accounts ADD COLUMN phone_enc TEXT;       -- the phone, encrypted with a server key
ALTER TABLE accounts ADD COLUMN plan TEXT;            -- 'random' or 'special'
ALTER TABLE accounts ADD COLUMN pin_hash TEXT;        -- HMAC of the app's PIN verifier, never the PIN
ALTER TABLE accounts ADD COLUMN seed_box TEXT;        -- key backup sealed by the app's PIN, sealed again here
ALTER TABLE accounts ADD COLUMN pin_failures INTEGER NOT NULL DEFAULT 0;
ALTER TABLE accounts ADD COLUMN pin_locked_until INTEGER NOT NULL DEFAULT 0;

-- One phone check at a time per signing key (sign-up, or a forgotten PIN for one number).
CREATE TABLE IF NOT EXISTS phone_checks (
  session_id TEXT PRIMARY KEY,
  purpose TEXT NOT NULL,                 -- 'signup' or 'recover:<number>'
  phone_hash TEXT NOT NULL,
  phone_enc TEXT NOT NULL,
  code_hash TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  expires_at INTEGER NOT NULL,
  verified_at INTEGER
);

CREATE TABLE IF NOT EXISTS emails (
  address TEXT PRIMARY KEY,              -- the part before @, lowercase
  session_id TEXT,
  status TEXT NOT NULL CHECK (status IN ('reserved', 'taken')),
  kind TEXT NOT NULL CHECK (kind IN ('random', 'special')),
  reserved_until INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS emails_owner ON emails (session_id, status);
