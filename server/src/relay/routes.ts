import type { FastifyPluginAsync } from 'fastify';
import type { AppContext } from '../app.js';
import { ApiError } from '../lib/errors.js';
import { requireSession } from '../account/session.js';
import { isSubscriptionActive } from '../billing/subscription.js';
import { parseLastStatus } from '../devices/routes.js';

interface DeviceRelayRow {
  device_id: string;
  user_id: number | null;
  last_status: string | null;
  last_seen_at: number | null;
}

interface UserSubRow {
  subscription_status: string | null;
  current_period_end: number | null;
}

function normalizeQuery(raw: unknown): Record<string, string> {
  if (!raw || typeof raw !== 'object') return {};
  const out: Record<string, string> = {};
  for (const [key, value] of Object.entries(raw as Record<string, unknown>)) {
    if (Array.isArray(value)) {
      if (value.length > 0 && value[0] !== undefined) {
        out[key] = String(value[0]);
      }
    } else if (value !== undefined && value !== null) {
      out[key] = String(value);
    }
  }
  return out;
}

/**
 * Relay proxy endpoint: ALL /api/devices/:deviceId/tv/*
 * Strict check order (docs/implementation.md 7.4 & protocol/server-api.md):
 *   1. Session (401 unauthorized)
 *   2. Ownership (404 not_found)
 *   3. Subscription active (402 subscription_required)
 *   4. Rate limit 60 req/min per TV (429 rate_limited)
 *   5. Device online (503 device_offline with lastStatus & lastSeenAt)
 *   6. Forward request to TV with 10s timeout (504 timeout)
 */
export function relayRoutes(ctx: AppContext): FastifyPluginAsync {
  return async (app) => {
    app.all<{ Params: { deviceId: string; '*': string } }>(
      '/api/devices/:deviceId/tv/*',
      async (req, reply) => {
        // 1. Session
        const session = requireSession(ctx.db, req);
        const { deviceId } = req.params;

        // 2. Ownership
        const device = ctx.db
          .prepare(
            'SELECT device_id, user_id, last_status, last_seen_at FROM devices WHERE device_id = ? AND user_id = ?',
          )
          .get(deviceId, session.userId) as DeviceRelayRow | undefined;

        if (!device) {
          throw new ApiError(404, 'not_found', 'Device not found');
        }

        // 3. Subscription active
        const user = ctx.db
          .prepare('SELECT subscription_status, current_period_end FROM users WHERE id = ?')
          .get(session.userId) as UserSubRow | undefined;

        if (!user || !isSubscriptionActive(user.subscription_status, user.current_period_end)) {
          throw new ApiError(
            402,
            'subscription_required',
            'Active subscription required for remote access',
          );
        }

        // 4. Rate limit (60 req/min per TV)
        if (!ctx.rateLimiters.relay.take(deviceId)) {
          throw new ApiError(429, 'rate_limited', 'Too many requests for this TV');
        }

        // 5. Device online
        if (!ctx.hub.isOnline(deviceId)) {
          throw new ApiError(503, 'device_offline', 'TV is currently offline', {
            lastStatus: parseLastStatus(device.last_status),
            lastSeenAt: device.last_seen_at ?? null,
          });
        }

        // 6. Forward request
        const wildcard = req.params['*'] ?? '';
        const tvPath = wildcard.startsWith('/') ? wildcard : `/${wildcard}`;
        const method = req.method.toUpperCase();
        const query = normalizeQuery(req.query);
        const body = method === 'GET' || method === 'HEAD' ? null : (req.body ?? null);

        try {
          const tvRes = await ctx.hub.request(
            deviceId,
            method,
            tvPath,
            query,
            body,
            ctx.config.relayTimeoutMs,
          );
          const status =
            Number.isInteger(tvRes.status) && tvRes.status >= 100 && tvRes.status <= 599
              ? tvRes.status
              : 502;
          return reply.code(status).send(tvRes.body);
        } catch (err) {
          if (err instanceof ApiError && err.code === 'device_offline') {
            const latest = ctx.db
              .prepare('SELECT last_status, last_seen_at FROM devices WHERE device_id = ?')
              .get(deviceId) as { last_status: string | null; last_seen_at: number | null } | undefined;
            throw new ApiError(503, 'device_offline', err.message, {
              lastStatus: parseLastStatus(latest?.last_status ?? device.last_status),
              lastSeenAt: latest?.last_seen_at ?? device.last_seen_at ?? null,
            });
          }
          throw err;
        }
      },
    );
  };
}
