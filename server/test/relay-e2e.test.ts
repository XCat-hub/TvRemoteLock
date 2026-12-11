import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import WebSocket from 'ws';
import { buildApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';

function createWsQueue(ws: WebSocket) {
  const queue: unknown[] = [];
  const waiters: Array<(msg: unknown) => void> = [];

  ws.on('message', (data) => {
    const parsed = JSON.parse(data.toString('utf8'));
    const waiter = waiters.shift();
    if (waiter) waiter(parsed);
    else queue.push(parsed);
  });

  return {
    next(timeoutMs = 3000): Promise<Record<string, unknown>> {
      if (queue.length > 0) {
        return Promise.resolve(queue.shift() as Record<string, unknown>);
      }
      return new Promise((resolve, reject) => {
        const timer = setTimeout(() => {
          const idx = waiters.indexOf(onMsg);
          if (idx >= 0) waiters.splice(idx, 1);
          reject(new Error('Timed out waiting for WebSocket message'));
        }, timeoutMs);
        const onMsg = (msg: unknown) => {
          clearTimeout(timer);
          resolve(msg as Record<string, unknown>);
        };
        waiters.push(onMsg);
      });
    },
  };
}

function connectWs(url: string): Promise<WebSocket> {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(url);
    ws.once('open', () => resolve(ws));
    ws.once('error', reject);
  });
}

describe('relay WebSocket end-to-end', () => {
  it('completes TV hello, bind code, status push, subscription check, relay forward, offline cache, timeout, and unbound on account delete', async () => {
    const config = loadConfig({
      DATABASE_PATH: ':memory:',
      PORT: '0',
      HOST: '127.0.0.1',
      PUBLIC_URL: 'http://127.0.0.1',
      RELAY_TIMEOUT_MS: '250',
      WS_HELLO_TIMEOUT_MS: '250',
      WS_HEARTBEAT_TIMEOUT_MS: '5000',
    });

    const app = await buildApp(config, { logger: false });
    const address = await app.listen({ port: 0, host: '127.0.0.1' });
    const wsUrl = address.replace(/^http/, 'ws') + '/ws/device';

    try {
      // 1. Hello timeout when silent
      const silentWs = await connectWs(wsUrl);
      const silentQueue = createWsQueue(silentWs);
      const timeoutMsg = await silentQueue.next();
      assert.equal(timeoutMsg.type, 'hello_error');
      assert.equal(timeoutMsg.reason, 'hello_timeout');

      // 2. Register TV device
      const deviceId = '3f2c9a1e-0000-4000-8000-000000000001';
      const secret = 'super-secret-device-token-12345';
      const devReg = await fetch(`${address}/api/device/register`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({
          deviceId,
          secret,
          deviceName: 'Living Room TV',
          appVersion: '0.1.0',
        }),
      });
      assert.equal(devReg.status, 201);

      // 3. Invalid secret -> hello_error
      const badWs = await connectWs(wsUrl);
      const badQueue = createWsQueue(badWs);
      badWs.send(
        JSON.stringify({
          type: 'hello',
          deviceId,
          secret: 'wrong-secret',
          appVersion: '0.1.0',
          protocolVersion: 1,
        }),
      );
      const badHello = await badQueue.next();
      assert.equal(badHello.type, 'hello_error');
      assert.equal(badHello.reason, 'invalid_credentials');

      // 4. Valid TV connection -> hello_ok
      const tvWs = await connectWs(wsUrl);
      const tvQueue = createWsQueue(tvWs);
      tvWs.send(
        JSON.stringify({
          type: 'hello',
          deviceId,
          secret,
          appVersion: '0.1.0',
          protocolVersion: 1,
        }),
      );
      const helloOk = await tvQueue.next();
      assert.equal(helloOk.type, 'hello_ok');
      assert.equal(helloOk.bound, false);
      assert.equal(helloOk.accountMask, null);
      assert.equal(typeof helloOk.serverTimeMs, 'number');

      // 5. TV requests bind code
      tvWs.send(JSON.stringify({ type: 'get_bind_code' }));
      const bindCodeMsg = await tvQueue.next();
      assert.equal(bindCodeMsg.type, 'bind_code');
      assert.match(bindCodeMsg.code as string, /^\d{6}$/);
      assert.ok((bindCodeMsg.expiresAt as number) > Date.now());

      // 6. Parent registers & binds TV
      const regRes = await fetch(`${address}/api/account/register`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ email: 'parent@example.com', password: 'password123' }),
      });
      assert.equal(regRes.status, 201);
      const { token } = (await regRes.json()) as { token: string };

      const bindRes = await fetch(`${address}/api/devices/bind`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ code: bindCodeMsg.code }),
      });
      assert.equal(bindRes.status, 200);

      // TV receives `bound` notification
      const boundMsg = await tvQueue.next();
      assert.deepEqual(boundMsg, {
        type: 'bound',
        accountMask: 'p***@example.com',
      });

      // 7. TV pushes status frame
      const sampleStatus = {
        date: '2026-12-08',
        enabled: true,
        limitMinutes: 120,
        usedSeconds: 3600,
        bonusSeconds: 0,
        remainingSeconds: 3600,
        state: 'unlocked',
        lockReason: null,
        protection: { accessibility: true, selfHeal: false },
        deviceName: 'Living Room TV',
        deviceTimeMs: 1796700000000,
      };
      tvWs.send(JSON.stringify({ type: 'status', status: sampleStatus }));
      // Wait briefly for DB update
      await new Promise((r) => setTimeout(r, 30));

      const devicesRes = await fetch(`${address}/api/devices`, {
        headers: { authorization: `Bearer ${token}` },
      });
      const devicesJson = (await devicesRes.json()) as {
        devices: Array<{ online: boolean; lastStatus: unknown }>;
      };
      assert.equal(devicesJson.devices.length, 1);
      assert.equal(devicesJson.devices[0].online, true);
      assert.deepEqual(devicesJson.devices[0].lastStatus, sampleStatus);

      // 8. Without active subscription -> 402 subscription_required
      const noSubRes = await fetch(`${address}/api/devices/${deviceId}/tv/status`, {
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(noSubRes.status, 402);
      assert.equal(((await noSubRes.json()) as { error: string }).error, 'subscription_required');

      // 9. Activate subscription and relay GET /status + POST /bonus
      app.ctx.db
        .prepare(
          'UPDATE users SET subscription_status = ?, current_period_end = ? WHERE email = ?',
        )
        .run('active', Date.now() + 7 * 24 * 60 * 60 * 1000, 'parent@example.com');

      const statusPromise = fetch(`${address}/api/devices/${deviceId}/tv/status?foo=bar`, {
        headers: { authorization: `Bearer ${token}` },
      });
      const reqFrame1 = await tvQueue.next();
      assert.equal(reqFrame1.type, 'request');
      assert.equal(reqFrame1.method, 'GET');
      assert.equal(reqFrame1.path, '/status');
      assert.deepEqual(reqFrame1.query, { foo: 'bar' });
      assert.equal(reqFrame1.body, null);

      tvWs.send(
        JSON.stringify({
          type: 'response',
          id: reqFrame1.id,
          status: 200,
          body: sampleStatus,
        }),
      );
      const statusHttpRes = await statusPromise;
      assert.equal(statusHttpRes.status, 200);
      assert.deepEqual(await statusHttpRes.json(), sampleStatus);

      // POST /bonus with JSON body and status passthrough
      const bonusPromise = fetch(`${address}/api/devices/${deviceId}/tv/bonus`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ minutes: 10 }),
      });
      const reqFrame2 = await tvQueue.next();
      assert.equal(reqFrame2.type, 'request');
      assert.equal(reqFrame2.method, 'POST');
      assert.equal(reqFrame2.path, '/bonus');
      assert.deepEqual(reqFrame2.body, { minutes: 10 });

      const updatedStatus = { ...sampleStatus, bonusSeconds: 600, remainingSeconds: 4200 };
      tvWs.send(
        JSON.stringify({
          type: 'response',
          id: reqFrame2.id,
          status: 200,
          body: updatedStatus,
        }),
      );
      const bonusHttpRes = await bonusPromise;
      assert.equal(bonusHttpRes.status, 200);
      assert.deepEqual(await bonusHttpRes.json(), updatedStatus);

      // 10. Timeout -> 504 timeout when TV does not reply
      const timeoutPromise = fetch(`${address}/api/devices/${deviceId}/tv/lock`, {
        method: 'POST',
        headers: { authorization: `Bearer ${token}` },
      });
      const ignoredFrame = await tvQueue.next();
      assert.equal(ignoredFrame.path, '/lock');
      const timeoutHttpRes = await timeoutPromise;
      assert.equal(timeoutHttpRes.status, 504);
      assert.equal(((await timeoutHttpRes.json()) as { error: string }).error, 'timeout');

      // 11. Disconnect TV -> 503 device_offline with cached lastStatus and lastSeenAt
      await new Promise<void>((resolve) => {
        tvWs.once('close', () => resolve());
        tvWs.close();
      });
      await new Promise((r) => setTimeout(r, 30));

      const offlineRes = await fetch(`${address}/api/devices/${deviceId}/tv/status`, {
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(offlineRes.status, 503);
      const offlineJson = (await offlineRes.json()) as {
        error: string;
        lastStatus: unknown;
        lastSeenAt: number | null;
      };
      assert.equal(offlineJson.error, 'device_offline');
      assert.deepEqual(offlineJson.lastStatus, sampleStatus);
      assert.equal(typeof offlineJson.lastSeenAt, 'number');

      // 12. Reconnect TV -> hello_ok reflects bound state; delete account pushes `unbound`
      const tvWs2 = await connectWs(wsUrl);
      const tvQueue2 = createWsQueue(tvWs2);
      tvWs2.send(
        JSON.stringify({
          type: 'hello',
          deviceId,
          secret,
          appVersion: '0.1.0',
          protocolVersion: 1,
        }),
      );
      const helloOk2 = await tvQueue2.next();
      assert.equal(helloOk2.type, 'hello_ok');
      assert.equal(helloOk2.bound, true);
      assert.equal(helloOk2.accountMask, 'p***@example.com');

      // Schedule cancellation so account deletion is allowed
      app.ctx.db
        .prepare('UPDATE users SET subscription_status = ? WHERE email = ?')
        .run('scheduled_cancel', 'parent@example.com');

      const delAccountRes = await fetch(`${address}/api/account`, {
        method: 'DELETE',
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(delAccountRes.status, 200);

      const unboundMsg = await tvQueue2.next();
      assert.deepEqual(unboundMsg, { type: 'unbound' });

      tvWs2.close();
    } finally {
      await app.close();
    }
  });

  it('immediately fails in-flight request on TV disconnect and enforces 60 req/min relay rate limit', async () => {
    const config = loadConfig({
      DATABASE_PATH: ':memory:',
      PORT: '0',
      HOST: '127.0.0.1',
      PUBLIC_URL: 'http://127.0.0.1',
      RELAY_TIMEOUT_MS: '5000',
    });

    const app = await buildApp(config, { logger: false });
    const address = await app.listen({ port: 0, host: '127.0.0.1' });
    const wsUrl = address.replace(/^http/, 'ws') + '/ws/device';

    try {
      const deviceId = 'tv-rl-1';
      const secret = 'secret-for-rate-limit-test-12345';
      await fetch(`${address}/api/device/register`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ deviceId, secret, deviceName: 'Kids TV', appVersion: '0.1.0' }),
      });

      const regRes = await fetch(`${address}/api/account/register`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ email: 'rl@example.com', password: 'password123' }),
      });
      const { token } = (await regRes.json()) as { token: string };

      const user = app.ctx.db
        .prepare('SELECT id FROM users WHERE email = ?')
        .get('rl@example.com') as { id: number };
      app.ctx.db
        .prepare('UPDATE users SET subscription_status = ?, current_period_end = ? WHERE id = ?')
        .run('active', Date.now() + 86_400_000, user.id);
      app.ctx.db
        .prepare('UPDATE devices SET user_id = ?, bound_at = ? WHERE device_id = ?')
        .run(user.id, Date.now(), deviceId);

      // Connect TV and auto-reply to requests
      const tvWs = await connectWs(wsUrl);
      const tvQueue = createWsQueue(tvWs);
      tvWs.send(
        JSON.stringify({
          type: 'hello',
          deviceId,
          secret,
          appVersion: '0.1.0',
          protocolVersion: 1,
        }),
      );
      const ok = await tvQueue.next();
      assert.equal(ok.type, 'hello_ok');

      // 1. In-flight request immediately fails with 503 when TV disconnects
      const inflight = fetch(`${address}/api/devices/${deviceId}/tv/status`, {
        headers: { authorization: `Bearer ${token}` },
      });
      const reqFrame = await tvQueue.next();
      assert.equal(reqFrame.type, 'request');
      tvWs.close();
      const disconnectedRes = await inflight;
      assert.equal(disconnectedRes.status, 503);
      assert.equal(((await disconnectedRes.json()) as { error: string }).error, 'device_offline');

      // 2. Reconnect TV and hit 60/min rate limit (1 already used above -> 59 more succeed, 61st gets 429)
      const tvWs2 = await connectWs(wsUrl);
      const tvQueue2 = createWsQueue(tvWs2);
      tvWs2.send(
        JSON.stringify({
          type: 'hello',
          deviceId,
          secret,
          appVersion: '0.1.0',
          protocolVersion: 1,
        }),
      );
      await tvQueue2.next();

      tvWs2.on('message', (data) => {
        const m = JSON.parse(data.toString('utf8'));
        if (m.type === 'request') {
          tvWs2.send(JSON.stringify({ type: 'response', id: m.id, status: 200, body: { ok: true } }));
        }
      });

      for (let i = 0; i < 59; i++) {
        const res = await fetch(`${address}/api/devices/${deviceId}/tv/status`, {
          headers: { authorization: `Bearer ${token}` },
        });
        assert.equal(res.status, 200);
      }

      const limited = await fetch(`${address}/api/devices/${deviceId}/tv/status`, {
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(limited.status, 429);
      assert.equal(((await limited.json()) as { error: string }).error, 'rate_limited');

      tvWs2.close();
    } finally {
      await app.close();
    }
  });
});
