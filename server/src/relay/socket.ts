import type { FastifyInstance } from 'fastify';
import { WebSocketServer, type WebSocket } from 'ws';
import type { AppContext } from '../app.js';
import { hashToken, maskEmail, randomBindCode, timingSafeEqualHex } from '../lib/crypto.js';
import type { DeviceToServer, ServerToDevice } from './messages.js';

const BIND_CODE_TTL_MS = 10 * 60 * 1000;

interface DeviceWithOwnerRow {
  device_id: string;
  secret_hash: string;
  device_name: string | null;
  user_id: number | null;
  app_version: string | null;
  user_email: string | null;
}

function sendFrame(ws: WebSocket, msg: ServerToDevice): void {
  if (ws.readyState === ws.OPEN) {
    ws.send(JSON.stringify(msg));
  }
}

function generateAndStoreBindCode(ctx: AppContext, deviceId: string, now = Date.now()): {
  code: string;
  expiresAt: number;
} {
  const expiresAt = now + BIND_CODE_TTL_MS;

  const insertTx = ctx.db.transaction(() => {
    ctx.db.prepare('DELETE FROM bind_codes WHERE expires_at <= ? OR device_id = ?').run(now, deviceId);

    for (let attempt = 0; attempt < 20; attempt++) {
      const code = randomBindCode();
      const result = ctx.db
        .prepare('INSERT OR IGNORE INTO bind_codes (code, device_id, expires_at) VALUES (?, ?, ?)')
        .run(code, deviceId, expiresAt);
      if (result.changes > 0) {
        return { code, expiresAt };
      }
    }
    throw new Error('Failed to generate unique bind code');
  });

  return insertTx();
}

/**
 * TV WebSocket relay endpoint mounted at `/ws/device`.
 * - Must send valid `hello` frame within `wsHelloTimeoutMs` (default 10s).
 * - Monitors ping/pong and message activity; terminates after `wsHeartbeatTimeoutMs` (default 90s) of silence.
 *
 * See protocol/relay.md and docs/implementation.md sections 4.7, 7.3.
 */
export function attachDeviceSocket(app: FastifyInstance, ctx: AppContext): void {
  const wss = new WebSocketServer({ noServer: true, maxPayload: 1024 * 1024 });

  app.server.on('upgrade', (req, socket, head) => {
    const url = new URL(req.url ?? '/', 'http://localhost');
    if (url.pathname !== '/ws/device') {
      socket.destroy();
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      wss.emit('connection', ws);
    });
  });

  wss.on('connection', (ws) => {
    let deviceId: string | null = null;
    let closed = false;

    const helloTimeoutMs = ctx.config.wsHelloTimeoutMs;
    const heartbeatTimeoutMs = ctx.config.wsHeartbeatTimeoutMs;

    let helloTimer: NodeJS.Timeout | null = setTimeout(() => {
      if (deviceId === null && !closed) {
        sendFrame(ws, { type: 'hello_error', reason: 'hello_timeout' });
        ws.close(4001, 'hello_timeout');
      }
    }, helloTimeoutMs);
    helloTimer.unref();

    let heartbeatTimer: NodeJS.Timeout = setTimeout(() => {
      ws.terminate();
    }, heartbeatTimeoutMs);
    heartbeatTimer.unref();

    const resetHeartbeat = () => {
      clearTimeout(heartbeatTimer);
      heartbeatTimer = setTimeout(() => {
        ws.terminate();
      }, heartbeatTimeoutMs);
      heartbeatTimer.unref();
    };

    const touchLastSeen = () => {
      if (!deviceId) return;
      try {
        ctx.db
          .prepare('UPDATE devices SET last_seen_at = ? WHERE device_id = ?')
          .run(Date.now(), deviceId);
      } catch {
        // Ignore if DB already closed during shutdown
      }
    };

    ws.on('ping', () => {
      resetHeartbeat();
      touchLastSeen();
    });

    ws.on('pong', () => {
      resetHeartbeat();
      touchLastSeen();
    });

    ws.on('error', (err) => {
      app.log.debug({ err, deviceId }, 'Device WebSocket error');
    });

    ws.on('message', (data) => {
      resetHeartbeat();

      let parsed: unknown;
      try {
        parsed = JSON.parse(data.toString('utf8'));
      } catch {
        if (deviceId === null) {
          sendFrame(ws, { type: 'hello_error', reason: 'invalid_json' });
          ws.close(4001, 'invalid_json');
        }
        return;
      }

      if (!parsed || typeof parsed !== 'object') {
        if (deviceId === null) {
          sendFrame(ws, { type: 'hello_error', reason: 'invalid_frame' });
          ws.close(4001, 'invalid_frame');
        }
        return;
      }

      const msg = parsed as DeviceToServer;

      if (deviceId === null) {
        if (msg.type !== 'hello') {
          sendFrame(ws, { type: 'hello_error', reason: 'hello_required' });
          ws.close(4001, 'hello_required');
          return;
        }

        const reqDeviceId = typeof msg.deviceId === 'string' ? msg.deviceId.trim() : '';
        const reqSecret = typeof msg.secret === 'string' ? msg.secret : '';
        if (!reqDeviceId || !reqSecret) {
          sendFrame(ws, { type: 'hello_error', reason: 'invalid_credentials' });
          ws.close(4001, 'invalid_credentials');
          return;
        }

        const row = ctx.db
          .prepare(
            `SELECT d.device_id, d.secret_hash, d.device_name, d.user_id, d.app_version,
                    u.email AS user_email
             FROM devices d
             LEFT JOIN users u ON u.id = d.user_id
             WHERE d.device_id = ?`,
          )
          .get(reqDeviceId) as DeviceWithOwnerRow | undefined;

        if (!row || !timingSafeEqualHex(row.secret_hash, hashToken(reqSecret))) {
          sendFrame(ws, { type: 'hello_error', reason: 'invalid_credentials' });
          ws.close(4001, 'invalid_credentials');
          return;
        }

        if (helloTimer) {
          clearTimeout(helloTimer);
          helloTimer = null;
        }

        const now = Date.now();
        deviceId = row.device_id;

        const appVersion =
          typeof msg.appVersion === 'string' && msg.appVersion.trim().length > 0
            ? msg.appVersion.trim().slice(0, 40)
            : null;
        const deviceName =
          typeof msg.deviceName === 'string' && msg.deviceName.trim().length > 0
            ? msg.deviceName.trim().slice(0, 100)
            : null;

        ctx.db
          .prepare(
            `UPDATE devices
             SET last_seen_at = ?,
                 app_version  = COALESCE(?, app_version),
                 device_name  = COALESCE(?, device_name)
             WHERE device_id = ?`,
          )
          .run(now, appVersion, deviceName, deviceId);

        ctx.hub.register(deviceId, ws);

        sendFrame(ws, {
          type: 'hello_ok',
          bound: row.user_id !== null,
          accountMask: row.user_email ? maskEmail(row.user_email) : null,
          serverTimeMs: now,
        });
        return;
      }

      switch (msg.type) {
        case 'response': {
          if (typeof msg.id === 'string' && typeof msg.status === 'number') {
            ctx.hub.handleResponse(deviceId, msg);
          }
          break;
        }
        case 'status': {
          if (msg.status && typeof msg.status === 'object' && !Array.isArray(msg.status)) {
            const statusObj = msg.status as Record<string, unknown>;
            const reportedName =
              typeof statusObj.deviceName === 'string' && statusObj.deviceName.trim().length > 0
                ? statusObj.deviceName.trim().slice(0, 100)
                : null;
            const now = Date.now();
            ctx.db
              .prepare(
                `UPDATE devices
                 SET last_status  = ?,
                     last_seen_at = ?,
                     device_name  = COALESCE(?, device_name)
                 WHERE device_id = ?`,
              )
              .run(JSON.stringify(msg.status), now, reportedName, deviceId);
          }
          break;
        }
        case 'get_bind_code': {
          const { code, expiresAt } = generateAndStoreBindCode(ctx, deviceId);
          sendFrame(ws, { type: 'bind_code', code, expiresAt });
          break;
        }
        default:
          break;
      }
    });

    ws.on('close', () => {
      closed = true;
      if (helloTimer) {
        clearTimeout(helloTimer);
        helloTimer = null;
      }
      clearTimeout(heartbeatTimer);
      if (deviceId) {
        touchLastSeen();
        ctx.hub.unregister(deviceId, ws);
      }
    });
  });

  app.addHook('onClose', async () => {
    ctx.hub.closeAll();
    await new Promise<void>((resolve) => {
      wss.close(() => resolve());
    });
  });
}
