// SQLite schema, see docs/implementation.md section 7.2.
export const SCHEMA = `
CREATE TABLE IF NOT EXISTS users (
  id                    INTEGER PRIMARY KEY AUTOINCREMENT,
  email                 TEXT NOT NULL UNIQUE,
  password_hash         TEXT NOT NULL,
  subscription_status   TEXT,
  current_period_end    INTEGER,
  creem_customer_id     TEXT,
  creem_subscription_id TEXT,
  created_at            INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS sessions (
  token_hash TEXT PRIMARY KEY,
  user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS web_tickets (
  ticket_hash TEXT PRIMARY KEY,
  user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at  INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS devices (
  device_id     TEXT PRIMARY KEY,
  secret_hash   TEXT NOT NULL,
  device_name   TEXT,
  user_id       INTEGER REFERENCES users(id) ON DELETE SET NULL,
  bound_at      INTEGER,
  last_seen_at  INTEGER,
  last_status   TEXT,
  app_version   TEXT,
  created_at    INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS bind_codes (
  code       TEXT PRIMARY KEY,
  device_id  TEXT NOT NULL REFERENCES devices(device_id) ON DELETE CASCADE,
  expires_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS webhook_events (
  event_id     TEXT PRIMARY KEY,
  event_type   TEXT NOT NULL,
  processed_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_sessions_user_id ON sessions(user_id);
CREATE INDEX IF NOT EXISTS idx_sessions_expires_at ON sessions(expires_at);
CREATE INDEX IF NOT EXISTS idx_web_tickets_expires_at ON web_tickets(expires_at);
CREATE INDEX IF NOT EXISTS idx_devices_user_id ON devices(user_id);
CREATE INDEX IF NOT EXISTS idx_bind_codes_device_id ON bind_codes(device_id);
CREATE INDEX IF NOT EXISTS idx_bind_codes_expires_at ON bind_codes(expires_at);
CREATE INDEX IF NOT EXISTS idx_users_creem_customer_id ON users(creem_customer_id);
CREATE INDEX IF NOT EXISTS idx_users_creem_subscription_id ON users(creem_subscription_id);
CREATE INDEX IF NOT EXISTS idx_webhook_events_processed_at ON webhook_events(processed_at);
`;
