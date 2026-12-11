import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { describe, it } from 'node:test';
import { buildApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import type { FetchLike } from '../src/billing/creem.js';

const WEBHOOK_SECRET = 'whsec_test_signing_secret_123';

function signWebhook(rawBody: string, secret = WEBHOOK_SECRET): string {
  return crypto.createHmac('sha256', secret).update(rawBody).digest('hex');
}

function createTestConfig() {
  return loadConfig({
    DATABASE_PATH: ':memory:',
    PUBLIC_URL: 'https://tvremotelock.example.com',
    SUPPORT_EMAIL: 'help@tvremotelock.example.com',
    TV_APK_URL: 'https://downloads.tvremotelock.example.com/tv.apk',
    MOBILE_APK_URL: 'https://downloads.tvremotelock.example.com/mobile.apk',
    CREEM_API_URL: 'https://test-api.creem.io',
    CREEM_API_KEY: 'creem_test_api_key',
    CREEM_WEBHOOK_SECRET: WEBHOOK_SECRET,
  });
}

function extractCookie(setCookieHeader: string | string[] | undefined, name: string): string {
  const list = Array.isArray(setCookieHeader)
    ? setCookieHeader
    : setCookieHeader
      ? [setCookieHeader]
      : [];
  for (const item of list) {
    if (item.startsWith(`${name}=`)) {
      return item.split(';')[0];
    }
  }
  return '';
}

function extractCsrfToken(html: string): string {
  const match = /name="_csrf"\s+value="([0-9a-f]+)"/.exec(html);
  assert.ok(match, 'expected hidden _csrf input in HTML');
  return match[1];
}

describe('Creem webhooks and web pages', () => {
  it('verifies webhook signatures and idempotently updates subscription lifecycle', async () => {
    const app = await buildApp(createTestConfig(), { logger: false });
    try {
      const regRes = await app.inject({
        method: 'POST',
        url: '/api/account/register',
        payload: { email: 'buyer@example.com', password: 'password123' },
      });
      const token = regRes.json().token as string;
      const userRow = app.ctx.db
        .prepare('SELECT id FROM users WHERE email = ?')
        .get('buyer@example.com') as { id: number };

      // 1. Missing or invalid signature rejected with 401
      const forgedBody = JSON.stringify({
        id: 'evt_forged',
        eventType: 'subscription.active',
        object: { id: 'sub_1', customer: 'cus_1', metadata: { userId: String(userRow.id) } },
      });
      const badSigRes = await app.inject({
        method: 'POST',
        url: '/api/webhooks/creem',
        headers: {
          'content-type': 'application/json',
          'creem-signature': 'deadbeef',
        },
        payload: forgedBody,
      });
      assert.equal(badSigRes.statusCode, 401);

      // 2. checkout.completed records creem_customer_id and creem_subscription_id
      const checkoutBody = JSON.stringify({
        id: 'evt_checkout_1',
        eventType: 'checkout.completed',
        object: {
          id: 'ch_123',
          customer: { id: 'cus_999' },
          subscription: { id: 'sub_999' },
          metadata: { userId: String(userRow.id) },
        },
      });
      const checkoutRes = await app.inject({
        method: 'POST',
        url: '/api/webhooks/creem',
        headers: {
          'content-type': 'application/json',
          'creem-signature': signWebhook(checkoutBody),
        },
        payload: checkoutBody,
      });
      assert.equal(checkoutRes.statusCode, 200);

      // Duplicate delivery returns 200 and does not break state
      const dupCheckoutRes = await app.inject({
        method: 'POST',
        url: '/api/webhooks/creem',
        headers: {
          'content-type': 'application/json',
          'creem-signature': signWebhook(checkoutBody),
        },
        payload: checkoutBody,
      });
      assert.equal(dupCheckoutRes.statusCode, 200);
      assert.equal(dupCheckoutRes.json().duplicate, true);

      // 3. subscription.paid activates subscription
      const periodEndIso = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString();
      const paidBody = JSON.stringify({
        id: 'evt_sub_paid_1',
        eventType: 'subscription.paid',
        object: {
          id: 'sub_999',
          customer: 'cus_999',
          status: 'active',
          current_period_end_date: periodEndIso,
        },
      });
      const paidRes = await app.inject({
        method: 'POST',
        url: '/api/webhooks/creem',
        headers: {
          'content-type': 'application/json',
          'creem-signature': signWebhook(paidBody),
        },
        payload: paidBody,
      });
      assert.equal(paidRes.statusCode, 200);

      let me = (
        await app.inject({
          method: 'GET',
          url: '/api/account/me',
          headers: { authorization: `Bearer ${token}` },
        })
      ).json();
      assert.equal(me.subscriptionActive, true);
      assert.equal(me.cancelScheduled, false);
      assert.equal(me.currentPeriodEnd, Date.parse(periodEndIso));

      // 4. subscription.scheduled_cancel keeps active=true and sets cancelScheduled=true
      const schedCancelBody = JSON.stringify({
        id: 'evt_sub_sched_cancel',
        eventType: 'subscription.scheduled_cancel',
        object: {
          id: 'sub_999',
          customer: 'cus_999',
          current_period_end_date: periodEndIso,
        },
      });
      const schedRes = await app.inject({
        method: 'POST',
        url: '/api/webhooks/creem',
        headers: {
          'content-type': 'application/json',
          'creem-signature': signWebhook(schedCancelBody),
        },
        payload: schedCancelBody,
      });
      assert.equal(schedRes.statusCode, 200);

      me = (
        await app.inject({
          method: 'GET',
          url: '/api/account/me',
          headers: { authorization: `Bearer ${token}` },
        })
      ).json();
      assert.equal(me.subscriptionActive, true);
      assert.equal(me.cancelScheduled, true);

      // 5. refund.created immediately invalidates subscription
      const refundBody = JSON.stringify({
        id: 'evt_refund_1',
        eventType: 'refund.created',
        object: {
          id: 'ref_1',
          customer: 'cus_999',
          subscription: 'sub_999',
        },
      });
      const refundRes = await app.inject({
        method: 'POST',
        url: '/api/webhooks/creem',
        headers: {
          'content-type': 'application/json',
          'creem-signature': signWebhook(refundBody),
        },
        payload: refundBody,
      });
      assert.equal(refundRes.statusCode, 200);

      me = (
        await app.inject({
          method: 'GET',
          url: '/api/account/me',
          headers: { authorization: `Bearer ${token}` },
        })
      ).json();
      assert.equal(me.subscriptionActive, false);
      assert.equal(me.cancelScheduled, false);
    } finally {
      await app.close();
    }
  });

  it('serves health, landing, legal pages, web login, one-time ticket auto-login, Creem redirects, and XSS/CSRF protections', async () => {
    const creemCalls: Array<{ url: string; apiKey: string | null; body: unknown }> = [];
    const mockFetch: FetchLike = async (input, init) => {
      const url = typeof input === 'string' ? input : input.toString();
      const headers = new Headers(init?.headers);
      const body = init?.body ? JSON.parse(String(init.body)) : null;
      creemCalls.push({ url, apiKey: headers.get('x-api-key'), body });

      if (url.endsWith('/v1/checkouts')) {
        return new Response(
          JSON.stringify({ checkout_url: 'https://checkout.creem.io/session/cs_test_1' }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      if (url.endsWith('/v1/customers/billing')) {
        return new Response(
          JSON.stringify({ customer_portal_link: 'https://portal.creem.io/p/cus_123' }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        );
      }
      return new Response('not found', { status: 404 });
    };

    const app = await buildApp(createTestConfig(), { logger: false, fetchImpl: mockFetch });
    try {
      // /health
      const health = await app.inject({ method: 'GET', url: '/health' });
      assert.equal(health.statusCode, 200);
      assert.deepEqual(health.json(), { ok: true });

      // / landing page
      const home = await app.inject({ method: 'GET', url: '/' });
      assert.equal(home.statusCode, 200);
      assert.match(home.body, /TvRemoteLock/);
      assert.match(home.body, /help@tvremotelock\.example\.com/);
      assert.match(home.body, /downloads\.tvremotelock\.example\.com\/tv\.apk/);
      assert.match(home.body, /downloads\.tvremotelock\.example\.com\/mobile\.apk/);
      assert.match(home.body, /WRITE_SECURE_SETTINGS/);
      assert.match(home.body, /\$3\.99/);
      assert.match(home.body, /\$29\.99/);

      // /privacy & /terms
      const privacy = await app.inject({ method: 'GET', url: '/privacy' });
      assert.equal(privacy.statusCode, 200);
      assert.match(privacy.body, /Privacy Policy/);
      assert.match(privacy.body, /Creem/);
      assert.match(privacy.body, /help@tvremotelock\.example\.com/);

      const terms = await app.inject({ method: 'GET', url: '/terms' });
      assert.equal(terms.statusCode, 200);
      assert.match(terms.body, /Terms of Service/);
      assert.match(terms.body, /Manage Subscription/);

      // /subscribe without session redirects to /login
      const unauthSub = await app.inject({ method: 'GET', url: '/subscribe' });
      assert.equal(unauthSub.statusCode, 303);
      assert.equal(unauthSub.headers.location, '/login');

      // Cross-origin POST /login blocked
      const crossOrigin = await app.inject({
        method: 'POST',
        url: '/login',
        headers: {
          'content-type': 'application/x-www-form-urlencoded',
          origin: 'https://evil.example',
        },
        payload: 'email=a@b.com&password=password123',
      });
      assert.equal(crossOrigin.statusCode, 403);

      // XSS payload in login email field is HTML-escaped in response
      const xssRes = await app.inject({
        method: 'POST',
        url: '/login',
        headers: { 'content-type': 'application/x-www-form-urlencoded' },
        payload: `email=${encodeURIComponent('"><script>alert(1)</script>@example.com')}&password=password123`,
      });
      assert.equal(xssRes.statusCode, 400);
      assert.doesNotMatch(xssRes.body, /<script>alert\(1\)<\/script>/);
      assert.match(xssRes.body, /&lt;script&gt;alert\(1\)&lt;\/script&gt;/);

      // Register account and test web form POST /login -> cookie + redirect /subscribe
      const regRes = await app.inject({
        method: 'POST',
        url: '/api/account/register',
        payload: { email: 'webuser@example.com', password: 'password123' },
      });
      const apiToken = regRes.json().token as string;

      const formLoginRes = await app.inject({
        method: 'POST',
        url: '/login',
        headers: { 'content-type': 'application/x-www-form-urlencoded' },
        payload: 'email=webuser%40example.com&password=password123',
      });
      assert.equal(formLoginRes.statusCode, 303);
      assert.equal(formLoginRes.headers.location, '/subscribe');
      assert.ok(extractCookie(formLoginRes.headers['set-cookie'], 'tvrl_session').length > 0);

      // Issue one-time web ticket
      const ticketRes = await app.inject({
        method: 'POST',
        url: '/api/account/web-ticket',
        headers: { authorization: `Bearer ${apiToken}` },
      });
      const ticketUrl = new URL(ticketRes.json().url as string);

      // Visiting /subscribe?ticket=... sets HttpOnly; Secure; SameSite=Lax cookie and redirects to /subscribe (stripping ticket!)
      const handoffRes = await app.inject({
        method: 'GET',
        url: `${ticketUrl.pathname}${ticketUrl.search}`,
      });
      assert.equal(handoffRes.statusCode, 303);
      assert.equal(handoffRes.headers.location, '/subscribe');
      const setCookie = String(handoffRes.headers['set-cookie']);
      assert.match(setCookie, /HttpOnly/i);
      assert.match(setCookie, /SameSite=Lax/i);
      assert.match(setCookie, /Secure/i);
      const sessionCookie = extractCookie(handoffRes.headers['set-cookie'], 'tvrl_session');
      assert.ok(sessionCookie.length > 0);

      // Replaying the same ticket without cookie redirects to /login?error=ticket_expired
      const replayTicketRes = await app.inject({
        method: 'GET',
        url: `${ticketUrl.pathname}${ticketUrl.search}`,
      });
      assert.equal(replayTicketRes.statusCode, 303);
      assert.equal(replayTicketRes.headers.location, '/login?error=ticket_expired');

      // Attach a creem_customer_id so Manage Subscription button appears
      app.ctx.db
        .prepare('UPDATE users SET creem_customer_id = ? WHERE email = ?')
        .run('cus_web_123', 'webuser@example.com');

      // Load /subscribe with session cookie
      const subPage = await app.inject({
        method: 'GET',
        url: '/subscribe',
        headers: { cookie: sessionCookie },
      });
      assert.equal(subPage.statusCode, 200);
      assert.match(subPage.body, /webuser@example\.com/);
      assert.match(subPage.body, /Manage Subscription/);
      const csrf = extractCsrfToken(subPage.body);

      // Missing CSRF rejected on checkout
      const badCsrf = await app.inject({
        method: 'POST',
        url: '/subscribe/checkout',
        headers: {
          cookie: sessionCookie,
          'content-type': 'application/x-www-form-urlencoded',
        },
        payload: 'productId=prod_tvremotelock_monthly&_csrf=bad',
      });
      assert.equal(badCsrf.statusCode, 403);

      // Valid checkout POST calls Creem and redirects 303 to checkout URL
      const checkoutRes = await app.inject({
        method: 'POST',
        url: '/subscribe/checkout',
        headers: {
          cookie: sessionCookie,
          'content-type': 'application/x-www-form-urlencoded',
        },
        payload: `productId=prod_tvremotelock_monthly&_csrf=${csrf}`,
      });
      assert.equal(checkoutRes.statusCode, 303);
      assert.equal(checkoutRes.headers.location, 'https://checkout.creem.io/session/cs_test_1');
      assert.equal(creemCalls.length, 1);
      assert.equal(creemCalls[0].apiKey, 'creem_test_api_key');

      // Valid manage POST calls Creem billing portal and redirects 303
      const manageRes = await app.inject({
        method: 'POST',
        url: '/subscribe/manage',
        headers: {
          cookie: sessionCookie,
          'content-type': 'application/x-www-form-urlencoded',
        },
        payload: `_csrf=${csrf}`,
      });
      assert.equal(manageRes.statusCode, 303);
      assert.equal(manageRes.headers.location, 'https://portal.creem.io/p/cus_123');
      assert.equal(creemCalls.length, 2);

      // /subscribe/done
      const donePage = await app.inject({ method: 'GET', url: '/subscribe/done' });
      assert.equal(donePage.statusCode, 200);
      assert.match(donePage.body, /Thank you/);

      // POST /logout destroys session and clears cookie
      const logoutRes = await app.inject({
        method: 'POST',
        url: '/logout',
        headers: {
          cookie: sessionCookie,
          'content-type': 'application/x-www-form-urlencoded',
        },
        payload: `_csrf=${csrf}`,
      });
      assert.equal(logoutRes.statusCode, 303);
      assert.equal(logoutRes.headers.location, '/login');

      const afterLogoutSub = await app.inject({
        method: 'GET',
        url: '/subscribe',
        headers: { cookie: sessionCookie },
      });
      assert.equal(afterLogoutSub.statusCode, 303);
      assert.equal(afterLogoutSub.headers.location, '/login');
    } finally {
      await app.close();
    }
  });
});
