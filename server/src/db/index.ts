import fs from 'node:fs';
import path from 'node:path';
import Database from 'better-sqlite3';
import { SCHEMA } from './schema.js';

export type Db = Database.Database;

const WEBHOOK_RETENTION_MS = 30 * 24 * 60 * 60 * 1000;

export function openDb(dbPath: string): Db {
  if (dbPath !== ':memory:') {
    fs.mkdirSync(path.dirname(path.resolve(dbPath)), { recursive: true });
  }
  const db = new Database(dbPath);
  db.pragma('journal_mode = WAL');
  db.pragma('foreign_keys = ON');
  db.pragma('busy_timeout = 5000');
  db.exec(SCHEMA);
  return db;
}

/**
 * Records a webhook event ID for idempotency.
 * Returns true if this is a newly seen event, false if already processed.
 */
export function recordWebhookEvent(
  db: Db,
  eventId: string,
  eventType: string,
  now = Date.now(),
): boolean {
  const result = db
    .prepare(
      'INSERT OR IGNORE INTO webhook_events (event_id, event_type, processed_at) VALUES (?, ?, ?)',
    )
    .run(eventId, eventType, now);
  return result.changes > 0;
}

/**
 * Removes expired sessions, web_tickets, bind_codes, and old webhook_events.
 */
export function cleanupExpiredRecords(
  db: Db,
  now = Date.now(),
): { sessions: number; webTickets: number; bindCodes: number; webhookEvents: number } {
  const sessions = db.prepare('DELETE FROM sessions WHERE expires_at <= ?').run(now).changes;
  const webTickets = db.prepare('DELETE FROM web_tickets WHERE expires_at <= ?').run(now).changes;
  const bindCodes = db.prepare('DELETE FROM bind_codes WHERE expires_at <= ?').run(now).changes;
  const webhookEvents = db
    .prepare('DELETE FROM webhook_events WHERE processed_at <= ?')
    .run(now - WEBHOOK_RETENTION_MS).changes;
  return { sessions, webTickets, bindCodes, webhookEvents };
}
