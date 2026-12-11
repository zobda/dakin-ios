# Dakin server

Cloudflare Workers + D1. It does not carry messages (those go over the Session network).
It maps six-digit numbers to Session accounts, and keeps rate limits and a security log.

## Requests

The app signs every request with its Session Ed25519 key (`src/auth.js`). The server
derives the caller's Session ID from that key, so each caller only reaches its own data.

| Route | What it does | Limit per hour |
|---|---|---|
| `GET /v1/me` | The caller's number, if any | - |
| `POST /v1/numbers/offer` | Six random numbers held for 15 minutes; asking again returns the same six | 5 |
| `GET /v1/numbers/check?number=` | Whether a number is free (for a special number) | 60 |
| `POST /v1/numbers/claim` `{number, kind}` | Takes a number from the caller's offer (`random`) or any free one (`special`) | 10 |
| `GET /v1/lookup?number=` | The Session ID behind a number, to start a chat | 60 |

Every IP is also limited to 600 requests an hour. Refused signatures and hit limits are
logged as suspicious in `audit_log` for the admin panel (part two).

Errors are short codes only: `invalid`, `auth`, `limit`, `unavailable`, `has_number`,
`not_found`, `failed`.

Prices are set in `src/numbers.js`, never taken from the app. Part one records a test
purchase without payment.

## Tests

    node --test test/*.test.js

## Deploy (needs a Cloudflare account)

    npx wrangler d1 create dakin           # put the id in wrangler.toml
    npx wrangler d1 execute dakin --remote --file schema.sql
    npx wrangler deploy
