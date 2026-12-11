# TvRemoteLock Server

Production backend and server-rendered web frontend for TvRemoteLock:
- **Accounts & Sessions**: registration, login, 30-day sessions (`Bearer` token + `HttpOnly` cookie), one-time 60-second web tickets, GDPR-compliant account deletion.
- **Device Management**: TV registration, 6-digit bind codes (10-minute TTL), device listing with online state and cached status, unbinding.
- **WebSocket Relay**: persistent `/ws/device` connections with 10s `hello` handshake, 90s heartbeat timeout, correlated HTTP-over-WS forwarding (`/api/devices/:deviceId/tv/*`).
- **Billing (Creem)**: checkout creation, customer billing portal, HMAC-SHA256 verified idempotent webhook handling (`/api/webhooks/creem`).
- **Website**: server-rendered landing page (`/`), Privacy Policy (`/privacy`), Terms of Service (`/terms`), web login (`/login`), subscription dashboard (`/subscribe`), payment completion (`/subscribe/done`), and health check (`/health`).

See [docs/implementation.md](../docs/implementation.md) Section 7 & 8 and [protocol/server-api.md](../protocol/server-api.md) for the full specification.

---

## Requirements

- **Node.js >= 22** (required by `engines.node` and native `better-sqlite3` build)

## Local Development

```bash
cp .env.example .env
npm install
npm run dev        # Development with auto-reload
npm run typecheck  # TypeScript strict check
npm run build      # Compile to dist/
npm test           # Run all automated tests
npm start          # Run compiled production build
```

---

## Environment Variables

| Variable | Default | Description |
| --- | --- | --- |
| `PORT` | `3000` | HTTP/WS listen port |
| `HOST` | `0.0.0.0` | Listen address |
| `PUBLIC_URL` | `http://localhost:3000` | Public HTTPS origin (used for web-ticket links, Creem `success_url`, and same-origin checks). Also accepts legacy `PUBLIC_BASE_URL`. |
| `TRUST_PROXY` | `false` | Set `true` behind Nginx/Caddy so `req.ip` reflects client IP for rate limiting |
| `COOKIE_SECURE` | auto (`PUBLIC_URL` starts with `https://`) | Set `Secure` attribute on session cookies |
| `DATABASE_PATH` | `./data/tvremotelock.db` | Path to SQLite database file (WAL mode enabled). Also accepts legacy `DB_PATH`. |
| `SUPPORT_EMAIL` | `support@tvremotelock.com` | Own-domain support email shown on website, Privacy Policy, and Terms (must match Creem review submission) |
| `TV_APK_URL` | GitHub Releases URL | Download link for Android TV APK |
| `MOBILE_APK_URL` | GitHub Releases URL | Download link for Android mobile APK |
| `CREEM_API_URL` | `https://test-api.creem.io` | Creem API base URL (`https://api.creem.io` in production). Also accepts `CREEM_API_BASE`. |
| `CREEM_API_KEY` | *(empty)* | Creem API secret key (`x-api-key`). Never commit to git. |
| `CREEM_WEBHOOK_SECRET` | *(empty)* | Creem webhook signing secret for `creem-signature` HMAC-SHA256 verification. |
| `CREEM_PLANS` | Built-in monthly/yearly examples | JSON array of `{ id, productId, name, price, interval, trialNote?, description?, featured? }` shown on `/` and `/subscribe`. |
| `RELAY_TIMEOUT_MS` | `10000` | Max milliseconds to wait for TV relay responses before returning `504 timeout`. |
| `WS_HELLO_TIMEOUT_MS` | `10000` | Max milliseconds after WS connect for TV to send valid `hello`. |
| `WS_HEARTBEAT_TIMEOUT_MS` | `90000` | Idle WebSocket timeout in milliseconds before disconnecting TV. |

---

## Production Deployment

> **Single-instance note**: Online TV WebSocket connections are held in process memory (`DeviceHub`). Deploy as a single Node.js instance behind a TLS-terminating reverse proxy.

### Docker

```bash
docker build -t tvremotelock-server .
docker run -d \
  --name tvremotelock \
  --restart unless-stopped \
  -p 127.0.0.1:3000:3000 \
  -v /var/lib/tvremotelock:/data \
  --env-file /etc/tvremotelock/server.env \
  tvremotelock-server
```

### Reverse Proxy (HTTPS + WSS)

#### Option A: Caddy (Automatic HTTPS)

```caddyfile
tvremotelock.example.com {
    reverse_proxy 127.0.0.1:3000
}
```

#### Option B: Nginx

```nginx
server {
    listen 443 ssl http2;
    server_name tvremotelock.example.com;

    ssl_certificate     /etc/letsencrypt/live/tvremotelock.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/tvremotelock.example.com/privkey.pem;

    location /ws/device {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 120s;
        proxy_send_timeout 120s;
    }

    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

**Important for Creem webhooks**: Ensure `/api/webhooks/creem` is **not** blocked by WAF/bot challenges (e.g., Cloudflare Bot Fight Mode). Creem webhook requests do not come from fixed IP ranges and are authenticated solely via the `creem-signature` HMAC-SHA256 header.

### Daily SQLite Backup (WAL-safe)

Use `sqlite3 .backup` rather than `cp` so backups remain consistent while WAL mode is active. Add to cron (`0 3 * * * /usr/local/bin/backup-tvremotelock.sh`):

```bash
#!/usr/bin/env bash
set -euo pipefail

DB_FILE="/var/lib/tvremotelock/tvremotelock.db"
BACKUP_DIR="/var/backups/tvremotelock"
DATE="$(date -u +%Y-%m-%d)"

mkdir -p "$BACKUP_DIR"
sqlite3 "$DB_FILE" ".backup '${BACKUP_DIR}/tvremotelock-${DATE}.db'"
gzip -f "${BACKUP_DIR}/tvremotelock-${DATE}.db"

# Keep last 30 days
find "$BACKUP_DIR" -name "tvremotelock-*.db.gz" -mtime +30 -delete
```

---

## Directory Structure

| Path | Description |
| --- | --- |
| `src/index.ts` | Process entrypoint and graceful shutdown |
| `src/app.ts` | Fastify assembly, plugins, periodic expired-record cleanup |
| `src/config.ts` | Environment configuration and `CREEM_PLANS` parsing |
| `src/db/` | SQLite WAL initialization, schema, indexes, cleanup & webhook idempotency helpers |
| `src/lib/` | `scrypt` password hashing, token crypto, email masking, rate limiters, unified error handler |
| `src/account/` | Account APIs, 30-day sessions, atomic 60s one-time web tickets |
| `src/devices/` | TV registration, binding, unbinding, bound device listing |
| `src/relay/` | `DeviceHub`, `/ws/device` WebSocket server, `/api/devices/:deviceId/tv/*` relay proxy |
| `src/billing/` | Subscription validity logic, isolated Creem REST client, raw-body verified webhook handler |
| `src/web/` | Server-rendered responsive HTML pages + `/health` |
| `test/` | Unit and end-to-end automated tests |
