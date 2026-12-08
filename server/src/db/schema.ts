// 数据表，见 docs/implementation.md 7.2。字段细节待阶段 2、3 落实。
export const SCHEMA = `
CREATE TABLE IF NOT EXISTS users (
  id                    INTEGER PRIMARY KEY,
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
`;
