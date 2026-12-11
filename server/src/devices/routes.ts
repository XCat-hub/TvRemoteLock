import type { FastifyPluginAsync } from 'fastify';
import type { AppContext } from '../app.js';
import { hashToken, maskEmail, timingSafeEqualHex } from '../lib/crypto.js';
import { ApiError } from '../lib/errors.js';
import { requireSession } from '../account/session.js';

export interface DeviceRow {
  device_id: string;
  secret_hash: string;
  device_name: string | null;
  user_id: number | null;
  bound_at: number | null;
  last_seen_at: number | null;
  last_status: string | null;
  app_version: string | null;
  created_at: number;
}

export function parseLastStatus(raw: string | null): unknown {
  if (!raw) return null;
  try {
    return JSON.parse(raw);
  } catch {
    return null;
  }
}

function formatDevice(ctx: AppContext, row: DeviceRow) {
  return {
    deviceId: row.device_id,
    deviceName: row.device_name || 'Android TV',
    online: ctx.hub.isOnline(row.device_id),
    lastSeenAt: row.last_seen_at ?? null,
    lastStatus: parseLastStatus(row.last_status),
    appVersion: row.app_version ?? null,
    boundAt: row.bound_at ?? null,
  };
}

// Device endpoints, see protocol/server-api.md and docs/implementation.md 7.3, 7.5
export function deviceRoutes(ctx: AppContext): FastifyPluginAsync {
  return async (app) => {
    // TV device identity registration
    app.post('/api/device/register', async (req, reply) => {
      if (!ctx.rateLimiters.deviceRegister.take(req.ip)) {
        throw new ApiError(429, 'rate_limited', 'Too many registration requests');
      }

      const body = (req.body ?? {}) as Record<string, unknown>;
      const deviceId = typeof body.deviceId === 'string' ? body.deviceId.trim() : '';
      const secret = typeof body.secret === 'string' ? body.secret : '';
      const deviceName =
        typeof body.deviceName === 'string' && body.deviceName.trim().length > 0
          ? body.deviceName.trim().slice(0, 100)
          : null;
      const appVersion =
        typeof body.appVersion === 'string' && body.appVersion.trim().length > 0
          ? body.appVersion.trim().slice(0, 40)
          : null;

      if (!deviceId || deviceId.length > 128 || secret.length < 16 || secret.length > 256) {
        throw new ApiError(
          400,
          'invalid_argument',
          'deviceId (1..128 chars) and secret (at least 16 chars) are required',
        );
      }

      const secretHash = hashToken(secret);
      const existing = ctx.db
        .prepare('SELECT * FROM devices WHERE device_id = ?')
        .get(deviceId) as DeviceRow | undefined;

      if (existing) {
        if (!timingSafeEqualHex(existing.secret_hash, secretHash)) {
          throw new ApiError(409, 'device_exists', 'Device is already registered with a different secret');
        }
        ctx.db
          .prepare(
            `UPDATE devices
             SET device_name = COALESCE(?, device_name),
                 app_version = COALESCE(?, app_version)
             WHERE device_id = ?`,
          )
          .run(deviceName, appVersion, deviceId);
        return reply.code(200).send({ ok: true });
      }

      ctx.db
        .prepare(
          `INSERT INTO devices (device_id, secret_hash, device_name, app_version, created_at)
           VALUES (?, ?, ?, ?, ?)`,
        )
        .run(deviceId, secretHash, deviceName, appVersion, Date.now());

      return reply.code(201).send({ ok: true });
    });

    // List bound TVs for current account
    app.get('/api/devices', async (req, reply) => {
      const session = requireSession(ctx.db, req);
      const rows = ctx.db
        .prepare('SELECT * FROM devices WHERE user_id = ? ORDER BY bound_at ASC, created_at ASC')
        .all(session.userId) as DeviceRow[];

      return reply.code(200).send({
        devices: rows.map((row) => formatDevice(ctx, row)),
      });
    });

    // Bind a TV using a 6-digit bind code
    app.post('/api/devices/bind', async (req, reply) => {
      const session = requireSession(ctx.db, req);
      if (!ctx.rateLimiters.bindAttempt.take(String(session.userId))) {
        throw new ApiError(429, 'rate_limited', 'Too many bind attempts, please try again later');
      }

      const body = (req.body ?? {}) as Record<string, unknown>;
      const code = typeof body.code === 'string' ? body.code.trim() : '';
      if (!/^\d{6}$/.test(code)) {
        throw new ApiError(400, 'invalid_bind_code', 'Invalid or expired bind code');
      }

      const now = Date.now();
      const bindTx = ctx.db.transaction((): DeviceRow => {
        const bindRow = ctx.db
          .prepare('SELECT code, device_id, expires_at FROM bind_codes WHERE code = ?')
          .get(code) as { code: string; device_id: string; expires_at: number } | undefined;

        if (!bindRow || bindRow.expires_at <= now) {
          if (bindRow) {
            ctx.db.prepare('DELETE FROM bind_codes WHERE code = ?').run(code);
          }
          throw new ApiError(400, 'invalid_bind_code', 'Invalid or expired bind code');
        }

        const device = ctx.db
          .prepare('SELECT * FROM devices WHERE device_id = ?')
          .get(bindRow.device_id) as DeviceRow | undefined;

        if (!device) {
          ctx.db.prepare('DELETE FROM bind_codes WHERE code = ?').run(code);
          throw new ApiError(400, 'invalid_bind_code', 'Invalid or expired bind code');
        }

        if (device.user_id !== null && device.user_id !== session.userId) {
          ctx.db.prepare('DELETE FROM bind_codes WHERE code = ?').run(code);
          throw new ApiError(409, 'already_bound', 'This TV is already bound to another account');
        }

        ctx.db.prepare('DELETE FROM bind_codes WHERE device_id = ?').run(device.device_id);
        ctx.db
          .prepare('UPDATE devices SET user_id = ?, bound_at = ? WHERE device_id = ?')
          .run(session.userId, device.bound_at ?? now, device.device_id);

        return ctx.db
          .prepare('SELECT * FROM devices WHERE device_id = ?')
          .get(device.device_id) as DeviceRow;
      });

      const boundDevice = bindTx();
      ctx.hub.send(boundDevice.device_id, {
        type: 'bound',
        accountMask: maskEmail(session.email),
      });

      return reply.code(200).send({
        device: formatDevice(ctx, boundDevice),
      });
    });

    // Unbind a TV from current account
    app.delete<{ Params: { deviceId: string } }>('/api/devices/:deviceId', async (req, reply) => {
      const session = requireSession(ctx.db, req);
      const { deviceId } = req.params;

      const result = ctx.db
        .prepare(
          `UPDATE devices
           SET user_id = NULL, bound_at = NULL, last_status = NULL
           WHERE device_id = ? AND user_id = ?`,
        )
        .run(deviceId, session.userId);

      if (result.changes === 0) {
        throw new ApiError(404, 'not_found', 'Device not found');
      }

      ctx.hub.send(deviceId, { type: 'unbound' });
      return reply.code(200).send({ ok: true });
    });
  };
}
