import type { FastifyPluginAsync } from 'fastify';
import type { AppContext } from '../app.js';
import { hashPassword, verifyPassword } from '../lib/crypto.js';
import { ApiError } from '../lib/errors.js';
import { isCancelScheduled, isSubscriptionActive } from '../billing/subscription.js';
import {
  createSession,
  createWebTicket,
  deleteSession,
  formatPublicUser,
  requireSession,
  type UserAccountRow,
} from './session.js';

const EMAIL_RE = /^[^\s@<>"'`]+@[^\s@<>"'`]+\.[^\s@<>"'`]+$/;

export function normalizeEmail(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const email = raw.trim().toLowerCase();
  if (email.length === 0 || email.length > 254 || !EMAIL_RE.test(email)) {
    return null;
  }
  return email;
}

function validatePassword(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  if (raw.length < 8 || raw.length > 128) return null;
  return raw;
}

// Account endpoints for mobile clients, see protocol/server-api.md and docs/implementation.md 7.3, 7.7
export function accountRoutes(ctx: AppContext): FastifyPluginAsync {
  return async (app) => {
    app.post('/api/account/register', async (req, reply) => {
      if (!ctx.rateLimiters.auth.take(req.ip)) {
        throw new ApiError(429, 'rate_limited', 'Too many requests, please try again later');
      }

      const body = (req.body ?? {}) as Record<string, unknown>;
      const email = normalizeEmail(body.email);
      const password = validatePassword(body.password);
      if (!email || !password) {
        throw new ApiError(
          400,
          'invalid_argument',
          'Valid email and password (at least 8 characters) are required',
        );
      }

      const existing = ctx.db
        .prepare('SELECT id FROM users WHERE email = ?')
        .get(email) as { id: number } | undefined;
      if (existing) {
        throw new ApiError(409, 'email_exists', 'An account with this email already exists');
      }

      const passwordHash = await hashPassword(password);
      const now = Date.now();

      let userId: number;
      try {
        const result = ctx.db
          .prepare('INSERT INTO users (email, password_hash, created_at) VALUES (?, ?, ?)')
          .run(email, passwordHash, now);
        userId = Number(result.lastInsertRowid);
      } catch (err) {
        const sqliteErr = err as { code?: string };
        if (sqliteErr?.code === 'SQLITE_CONSTRAINT_UNIQUE') {
          throw new ApiError(409, 'email_exists', 'An account with this email already exists');
        }
        throw err;
      }

      const session = createSession(ctx.db, userId, now);
      return reply.code(201).send({
        token: session.token,
        user: {
          email,
          subscriptionActive: false,
          currentPeriodEnd: null,
          cancelScheduled: false,
        },
      });
    });

    app.post('/api/account/login', async (req, reply) => {
      if (!ctx.rateLimiters.auth.take(req.ip)) {
        throw new ApiError(429, 'rate_limited', 'Too many requests, please try again later');
      }

      const body = (req.body ?? {}) as Record<string, unknown>;
      const email = normalizeEmail(body.email);
      const password = typeof body.password === 'string' ? body.password : '';
      if (!email || password.length === 0) {
        throw new ApiError(400, 'invalid_argument', 'Email and password are required');
      }

      const user = ctx.db
        .prepare('SELECT * FROM users WHERE email = ?')
        .get(email) as UserAccountRow | undefined;

      if (!user) {
        throw new ApiError(401, 'unauthorized', 'Invalid email or password');
      }

      const valid = await verifyPassword(password, user.password_hash);
      if (!valid) {
        throw new ApiError(401, 'unauthorized', 'Invalid email or password');
      }

      const now = Date.now();
      const session = createSession(ctx.db, user.id, now);
      return reply.code(200).send({
        token: session.token,
        user: formatPublicUser(user, now),
      });
    });

    app.post('/api/account/logout', async (req, reply) => {
      const session = requireSession(ctx.db, req);
      deleteSession(ctx.db, session.tokenHash);
      return reply.code(200).send({ ok: true });
    });

    app.get('/api/account/me', async (req, reply) => {
      const session = requireSession(ctx.db, req);
      const user = ctx.db
        .prepare('SELECT email, subscription_status, current_period_end FROM users WHERE id = ?')
        .get(session.userId) as
        | Pick<UserAccountRow, 'email' | 'subscription_status' | 'current_period_end'>
        | undefined;

      if (!user) {
        throw new ApiError(401, 'unauthorized', 'Account not found');
      }

      return reply.code(200).send(formatPublicUser(user));
    });

    app.delete('/api/account', async (req, reply) => {
      const session = requireSession(ctx.db, req);
      const user = ctx.db
        .prepare('SELECT id, subscription_status, current_period_end FROM users WHERE id = ?')
        .get(session.userId) as
        | Pick<UserAccountRow, 'id' | 'subscription_status' | 'current_period_end'>
        | undefined;

      if (!user) {
        throw new ApiError(401, 'unauthorized', 'Account not found');
      }

      if (
        isSubscriptionActive(user.subscription_status, user.current_period_end) &&
        !isCancelScheduled(user.subscription_status)
      ) {
        throw new ApiError(
          409,
          'active_subscription',
          'Please cancel your active subscription first.',
        );
      }

      const deleteAccountTx = ctx.db.transaction((userId: number): string[] => {
        const devices = ctx.db
          .prepare('SELECT device_id FROM devices WHERE user_id = ?')
          .all(userId) as Array<{ device_id: string }>;

        ctx.db
          .prepare(
            'UPDATE devices SET user_id = NULL, bound_at = NULL, last_status = NULL WHERE user_id = ?',
          )
          .run(userId);

        ctx.db.prepare('DELETE FROM users WHERE id = ?').run(userId);
        return devices.map((d) => d.device_id);
      });

      const unboundDeviceIds = deleteAccountTx(user.id);
      for (const deviceId of unboundDeviceIds) {
        ctx.hub.send(deviceId, { type: 'unbound' });
      }

      return reply.code(200).send({ ok: true });
    });

    app.post('/api/account/web-ticket', async (req, reply) => {
      const session = requireSession(ctx.db, req);
      const { ticket, expiresAt } = createWebTicket(ctx.db, session.userId);
      const url = `${ctx.config.publicUrl}/subscribe?ticket=${encodeURIComponent(ticket)}`;
      return reply.code(200).send({ url, expiresAt });
    });
  };
}
