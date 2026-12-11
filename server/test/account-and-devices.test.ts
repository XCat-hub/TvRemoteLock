import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { buildApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { maskEmail } from '../src/lib/crypto.js';
import { consumeWebTicket } from '../src/account/session.js';

function createTestConfig() {
  return loadConfig({
    DATABASE_PATH: ':memory:',
    PUBLIC_URL: 'https://tvremotelock.test',
    CREEM_WEBHOOK_SECRET: 'whsec_test_secret',
  });
}

describe('account and device APIs', () => {
  it('masks emails correctly', () => {
    assert.equal(maskEmail('parent@example.com'), 'p***@example.com');
    assert.equal(maskEmail('a@b.co'), 'a***@b.co');
    assert.equal(maskEmail('invalid'), '***');
  });

  it('handles register, login, me, logout, and web-ticket one-time consumption', async () => {
    const app = await buildApp(createTestConfig(), { logger: false });
    try {
      // Invalid email or short password
      const badRes = await app.inject({
        method: 'POST',
        url: '/api/account/register',
        payload: { email: 'not-an-email', password: 'short' },
      });
      assert.equal(badRes.statusCode, 400);
      assert.equal(badRes.json().error, 'invalid_argument');

      // Register with mixed case & whitespace -> normalized
      const regRes = await app.inject({
        method: 'POST',
        url: '/api/account/register',
        payload: { email: '  Parent@Example.COM  ', password: 'password123' },
      });
      assert.equal(regRes.statusCode, 201);
      const regBody = regRes.json();
      assert.ok(typeof regBody.token === 'string' && regBody.token.length === 64);
      assert.deepEqual(regBody.user, {
        email: 'parent@example.com',
        subscriptionActive: false,
        currentPeriodEnd: null,
        cancelScheduled: false,
      });

      // Duplicate registration -> 409 email_exists
      const dupRes = await app.inject({
        method: 'POST',
        url: '/api/account/register',
        payload: { email: 'parent@example.com', password: 'password123' },
      });
      assert.equal(dupRes.statusCode, 409);
      assert.equal(dupRes.json().error, 'email_exists');

      // Wrong password -> 401 unauthorized
      const wrongPwRes = await app.inject({
        method: 'POST',
        url: '/api/account/login',
        payload: { email: 'parent@example.com', password: 'wrongpassword' },
      });
      assert.equal(wrongPwRes.statusCode, 401);
      assert.equal(wrongPwRes.json().error, 'unauthorized');

      // Correct login
      const loginRes = await app.inject({
        method: 'POST',
        url: '/api/account/login',
        payload: { email: 'PARENT@example.com', password: 'password123' },
      });
      assert.equal(loginRes.statusCode, 200);
      const token = loginRes.json().token as string;
      assert.equal(loginRes.json().user.email, 'parent@example.com');

      // GET /api/account/me
      const meRes = await app.inject({
        method: 'GET',
        url: '/api/account/me',
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(meRes.statusCode, 200);
      assert.deepEqual(meRes.json(), {
        email: 'parent@example.com',
        subscriptionActive: false,
        currentPeriodEnd: null,
        cancelScheduled: false,
      });

      // POST /api/account/web-ticket (one-time)
      const ticketRes = await app.inject({
        method: 'POST',
        url: '/api/account/web-ticket',
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(ticketRes.statusCode, 200);
      const { url, expiresAt } = ticketRes.json();
      assert.ok(url.startsWith('https://tvremotelock.test/subscribe?ticket='));
      assert.ok(expiresAt > Date.now());

      const rawTicket = new URL(url).searchParams.get('ticket')!;
      const consumedUserId = consumeWebTicket(app.ctx.db, rawTicket);
      assert.ok(typeof consumedUserId === 'number' && consumedUserId > 0);
      // Replay must fail
      assert.equal(consumeWebTicket(app.ctx.db, rawTicket), null);

      // Logout invalidates token
      const logoutRes = await app.inject({
        method: 'POST',
        url: '/api/account/logout',
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(logoutRes.statusCode, 200);
      assert.deepEqual(logoutRes.json(), { ok: true });

      const meAfterLogout = await app.inject({
        method: 'GET',
        url: '/api/account/me',
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(meAfterLogout.statusCode, 401);
      assert.equal(meAfterLogout.json().error, 'unauthorized');
    } finally {
      await app.close();
    }
  });

  it('enforces auth rate limit (5 requests per IP per minute)', async () => {
    const app = await buildApp(createTestConfig(), { logger: false });
    try {
      for (let i = 0; i < 5; i++) {
        const res = await app.inject({
          method: 'POST',
          url: '/api/account/login',
          payload: { email: 'nobody@example.com', password: 'password123' },
        });
        assert.equal(res.statusCode, 401);
      }

      const blocked = await app.inject({
        method: 'POST',
        url: '/api/account/login',
        payload: { email: 'nobody@example.com', password: 'password123' },
      });
      assert.equal(blocked.statusCode, 429);
      assert.equal(blocked.json().error, 'rate_limited');
    } finally {
      await app.close();
    }
  });

  it('handles device registration, idempotency, conflict, binding, unbinding, and rate limits', async () => {
    const app = await buildApp(createTestConfig(), { logger: false });
    try {
      // Short secret rejected
      const badDev = await app.inject({
        method: 'POST',
        url: '/api/device/register',
        payload: { deviceId: 'tv-1', secret: 'too-short' },
      });
      assert.equal(badDev.statusCode, 400);
      assert.equal(badDev.json().error, 'invalid_argument');

      const secret = 'tv-secret-at-least-16-chars-long';
      // New device -> 201
      const reg1 = await app.inject({
        method: 'POST',
        url: '/api/device/register',
        payload: {
          deviceId: 'tv-1',
          secret,
          deviceName: 'Living Room TV',
          appVersion: '0.1.0',
        },
      });
      assert.equal(reg1.statusCode, 201);
      assert.deepEqual(reg1.json(), { ok: true });

      // Idempotent re-register with matching secret -> 200 and updates metadata
      const reg2 = await app.inject({
        method: 'POST',
        url: '/api/device/register',
        payload: {
          deviceId: 'tv-1',
          secret,
          deviceName: 'Family Room TV',
          appVersion: '0.2.0',
        },
      });
      assert.equal(reg2.statusCode, 200);

      // Mismatched secret -> 409 device_exists
      const regConflict = await app.inject({
        method: 'POST',
        url: '/api/device/register',
        payload: {
          deviceId: 'tv-1',
          secret: 'different-secret-16-chars-long',
        },
      });
      assert.equal(regConflict.statusCode, 409);
      assert.equal(regConflict.json().error, 'device_exists');

      // Register two accounts
      const user1Token = (
        await app.inject({
          method: 'POST',
          url: '/api/account/register',
          payload: { email: 'u1@example.com', password: 'password123' },
        })
      ).json().token as string;

      const user2Token = (
        await app.inject({
          method: 'POST',
          url: '/api/account/register',
          payload: { email: 'u2@example.com', password: 'password123' },
        })
      ).json().token as string;

      // Insert an expired bind code and a valid bind code
      app.ctx.db
        .prepare('INSERT INTO bind_codes (code, device_id, expires_at) VALUES (?, ?, ?)')
        .run('111111', 'tv-1', Date.now() - 1000);
      app.ctx.db
        .prepare('INSERT INTO bind_codes (code, device_id, expires_at) VALUES (?, ?, ?)')
        .run('482910', 'tv-1', Date.now() + 600_000);

      // Expired code rejected
      const expiredBind = await app.inject({
        method: 'POST',
        url: '/api/devices/bind',
        headers: { authorization: `Bearer ${user1Token}` },
        payload: { code: '111111' },
      });
      assert.equal(expiredBind.statusCode, 400);
      assert.equal(expiredBind.json().error, 'invalid_bind_code');

      // Valid bind succeeds
      const okBind = await app.inject({
        method: 'POST',
        url: '/api/devices/bind',
        headers: { authorization: `Bearer ${user1Token}` },
        payload: { code: '482910' },
      });
      assert.equal(okBind.statusCode, 200);
      assert.equal(okBind.json().device.deviceId, 'tv-1');
      assert.equal(okBind.json().device.deviceName, 'Family Room TV');
      assert.equal(okBind.json().device.appVersion, '0.2.0');
      assert.equal(okBind.json().device.online, false);

      // Code consumed -> re-use fails
      const replayBind = await app.inject({
        method: 'POST',
        url: '/api/devices/bind',
        headers: { authorization: `Bearer ${user2Token}` },
        payload: { code: '482910' },
      });
      assert.equal(replayBind.statusCode, 400);
      assert.equal(replayBind.json().error, 'invalid_bind_code');

      // New bind code while already bound to user1 -> user2 gets 409 already_bound
      app.ctx.db
        .prepare('INSERT INTO bind_codes (code, device_id, expires_at) VALUES (?, ?, ?)')
        .run('654321', 'tv-1', Date.now() + 600_000);
      const conflictBind = await app.inject({
        method: 'POST',
        url: '/api/devices/bind',
        headers: { authorization: `Bearer ${user2Token}` },
        payload: { code: '654321' },
      });
      assert.equal(conflictBind.statusCode, 409);
      assert.equal(conflictBind.json().error, 'already_bound');

      // GET /api/devices for user1
      const listRes = await app.inject({
        method: 'GET',
        url: '/api/devices',
        headers: { authorization: `Bearer ${user1Token}` },
      });
      assert.equal(listRes.statusCode, 200);
      assert.equal(listRes.json().devices.length, 1);

      // user2 cannot delete user1's device
      const delWrong = await app.inject({
        method: 'DELETE',
        url: '/api/devices/tv-1',
        headers: { authorization: `Bearer ${user2Token}` },
      });
      assert.equal(delWrong.statusCode, 404);

      // user1 unbinds device (also clears cached last_status)
      app.ctx.db
        .prepare('UPDATE devices SET last_status = ? WHERE device_id = ?')
        .run(JSON.stringify({ state: 'locked' }), 'tv-1');
      const delOk = await app.inject({
        method: 'DELETE',
        url: '/api/devices/tv-1',
        headers: { authorization: `Bearer ${user1Token}` },
      });
      assert.equal(delOk.statusCode, 200);

      const devRow = app.ctx.db
        .prepare('SELECT user_id, last_status FROM devices WHERE device_id = ?')
        .get('tv-1') as { user_id: number | null; last_status: string | null };
      assert.equal(devRow.user_id, null);
      assert.equal(devRow.last_status, null);

      // Bind attempt rate limit (user2 already made 2 attempts above; make 8 more then 11th fails)
      for (let i = 0; i < 8; i++) {
        const res = await app.inject({
          method: 'POST',
          url: '/api/devices/bind',
          headers: { authorization: `Bearer ${user2Token}` },
          payload: { code: '999999' },
        });
        assert.equal(res.statusCode, 400);
      }
      const rateLimitedBind = await app.inject({
        method: 'POST',
        url: '/api/devices/bind',
        headers: { authorization: `Bearer ${user2Token}` },
        payload: { code: '999999' },
      });
      assert.equal(rateLimitedBind.statusCode, 429);
      assert.equal(rateLimitedBind.json().error, 'rate_limited');
    } finally {
      await app.close();
    }
  });

  it('blocks account deletion while subscription is active unless scheduled_cancel', async () => {
    const app = await buildApp(createTestConfig(), { logger: false });
    try {
      const reg = await app.inject({
        method: 'POST',
        url: '/api/account/register',
        payload: { email: 'sub@example.com', password: 'password123' },
      });
      const token = reg.json().token as string;

      const futureEnd = Date.now() + 7 * 24 * 60 * 60 * 1000;
      app.ctx.db
        .prepare(
          'UPDATE users SET subscription_status = ?, current_period_end = ? WHERE email = ?',
        )
        .run('active', futureEnd, 'sub@example.com');

      // Active subscription blocks deletion
      const blockedDel = await app.inject({
        method: 'DELETE',
        url: '/api/account',
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(blockedDel.statusCode, 409);
      assert.equal(blockedDel.json().error, 'active_subscription');

      // Once scheduled_cancel, deletion is allowed
      app.ctx.db
        .prepare('UPDATE users SET subscription_status = ? WHERE email = ?')
        .run('scheduled_cancel', 'sub@example.com');

      const okDel = await app.inject({
        method: 'DELETE',
        url: '/api/account',
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(okDel.statusCode, 200);
      assert.deepEqual(okDel.json(), { ok: true });

      // Session is gone
      const me = await app.inject({
        method: 'GET',
        url: '/api/account/me',
        headers: { authorization: `Bearer ${token}` },
      });
      assert.equal(me.statusCode, 401);
    } finally {
      await app.close();
    }
  });
});
