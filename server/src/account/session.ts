import type { FastifyReply, FastifyRequest } from 'fastify';
import type { Db } from '../db/index.js';
import { hashToken, randomToken } from '../lib/crypto.js';
import { ApiError } from '../lib/errors.js';
import { isCancelScheduled, isSubscriptionActive } from '../billing/subscription.js';

export const SESSION_COOKIE_NAME = 'tvrl_session';
export const SESSION_TTL_MS = 30 * 24 * 60 * 60 * 1000;
export const WEB_TICKET_TTL_MS = 60 * 1000;

export interface SessionUser {
  userId: number;
  email: string;
  tokenHash: string;
}

export interface UserAccountRow {
  id: number;
  email: string;
  password_hash: string;
  subscription_status: string | null;
  current_period_end: number | null;
  creem_customer_id: string | null;
  creem_subscription_id: string | null;
  created_at: number;
}

export interface PublicUserAccount {
  email: string;
  subscriptionActive: boolean;
  currentPeriodEnd: number | null;
  cancelScheduled: boolean;
}

export function formatPublicUser(
  row: Pick<UserAccountRow, 'email' | 'subscription_status' | 'current_period_end'>,
  now = Date.now(),
): PublicUserAccount {
  return {
    email: row.email,
    subscriptionActive: isSubscriptionActive(row.subscription_status, row.current_period_end, now),
    currentPeriodEnd: row.current_period_end ?? null,
    cancelScheduled: isCancelScheduled(row.subscription_status),
  };
}

export function createSession(
  db: Db,
  userId: number,
  now = Date.now(),
): { token: string; tokenHash: string; expiresAt: number } {
  const token = randomToken(32);
  const tokenHash = hashToken(token);
  const expiresAt = now + SESSION_TTL_MS;
  db.prepare('INSERT INTO sessions (token_hash, user_id, expires_at) VALUES (?, ?, ?)').run(
    tokenHash,
    userId,
    expiresAt,
  );
  return { token, tokenHash, expiresAt };
}

export function extractSessionToken(req: FastifyRequest): string | null {
  const authHeader = req.headers.authorization;
  if (typeof authHeader === 'string') {
    const match = /^Bearer\s+(.+)$/i.exec(authHeader.trim());
    if (match && match[1].trim().length > 0) {
      return match[1].trim();
    }
  }
  const cookieToken = req.cookies?.[SESSION_COOKIE_NAME];
  if (typeof cookieToken === 'string' && cookieToken.trim().length > 0) {
    return cookieToken.trim();
  }
  return null;
}

/**
 * Resolve session from Authorization: Bearer header (mobile client) or HttpOnly Cookie (web).
 * Sessions expire after 30 days. See docs/implementation.md section 7.2.
 */
export function resolveSession(db: Db, req: FastifyRequest, now = Date.now()): SessionUser | null {
  const rawToken = extractSessionToken(req);
  if (!rawToken) return null;

  const tokenHash = hashToken(rawToken);
  const row = db
    .prepare(
      `SELECT s.token_hash, s.user_id, s.expires_at, u.email
       FROM sessions s
       JOIN users u ON u.id = s.user_id
       WHERE s.token_hash = ?`,
    )
    .get(tokenHash) as
    | { token_hash: string; user_id: number; expires_at: number; email: string }
    | undefined;

  if (!row) return null;
  if (row.expires_at <= now) {
    db.prepare('DELETE FROM sessions WHERE token_hash = ?').run(tokenHash);
    return null;
  }

  return {
    userId: row.user_id,
    email: row.email,
    tokenHash: row.token_hash,
  };
}

export function requireSession(db: Db, req: FastifyRequest, now = Date.now()): SessionUser {
  const session = resolveSession(db, req, now);
  if (!session) {
    throw new ApiError(401, 'unauthorized', 'Authentication required');
  }
  return session;
}

export function deleteSession(db: Db, tokenHash: string): void {
  db.prepare('DELETE FROM sessions WHERE token_hash = ?').run(tokenHash);
}

/** Create a one-time 60-second web login ticket for seamless app -> browser handoff. */
export function createWebTicket(
  db: Db,
  userId: number,
  now = Date.now(),
): { ticket: string; expiresAt: number } {
  const ticket = randomToken(32);
  const ticketHash = hashToken(ticket);
  const expiresAt = now + WEB_TICKET_TTL_MS;
  db.prepare('INSERT INTO web_tickets (ticket_hash, user_id, expires_at) VALUES (?, ?, ?)').run(
    ticketHash,
    userId,
    expiresAt,
  );
  return { ticket, expiresAt };
}

/**
 * Atomically verify and consume a one-time web login ticket inside a transaction.
 * Prevents replay even under concurrent requests.
 */
export function consumeWebTicket(db: Db, rawTicket: string, now = Date.now()): number | null {
  if (!rawTicket || rawTicket.trim().length === 0) return null;
  const ticketHash = hashToken(rawTicket.trim());

  const consume = db.transaction((): number | null => {
    const row = db
      .prepare('SELECT user_id, expires_at FROM web_tickets WHERE ticket_hash = ?')
      .get(ticketHash) as { user_id: number; expires_at: number } | undefined;

    if (!row) return null;
    db.prepare('DELETE FROM web_tickets WHERE ticket_hash = ?').run(ticketHash);

    if (row.expires_at <= now) return null;
    return row.user_id;
  });

  return consume();
}

export function setSessionCookie(reply: FastifyReply, token: string, secure: boolean): void {
  reply.setCookie(SESSION_COOKIE_NAME, token, {
    httpOnly: true,
    sameSite: 'lax',
    secure,
    path: '/',
    maxAge: Math.floor(SESSION_TTL_MS / 1000),
  });
}

export function clearSessionCookie(reply: FastifyReply, secure: boolean): void {
  reply.clearCookie(SESSION_COOKIE_NAME, {
    httpOnly: true,
    sameSite: 'lax',
    secure,
    path: '/',
  });
}
