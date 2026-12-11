import type { FastifyPluginAsync, FastifyReply, FastifyRequest } from 'fastify';
import type { AppContext } from '../app.js';
import { deriveCsrfToken, timingSafeEqualHex, verifyPassword } from '../lib/crypto.js';
import {
  clearSessionCookie,
  consumeWebTicket,
  createSession,
  deleteSession,
  resolveSession,
  setSessionCookie,
  type SessionUser,
  type UserAccountRow,
} from '../account/session.js';
import { normalizeEmail } from '../account/routes.js';
import { isCancelScheduled, isSubscriptionActive } from '../billing/subscription.js';
import { escapeHtml, layout } from './layout.js';

function applyHtmlHeaders(reply: FastifyReply, noStore = false): FastifyReply {
  reply
    .type('text/html; charset=utf-8')
    .header('X-Content-Type-Options', 'nosniff')
    .header('X-Frame-Options', 'DENY')
    .header('Referrer-Policy', 'strict-origin-when-cross-origin');
  if (noStore) {
    reply.header('Cache-Control', 'no-store');
  }
  return reply;
}

function isSameOrigin(ctx: AppContext, req: FastifyRequest): boolean {
  const originHeader = req.headers.origin;
  const refererHeader = req.headers.referer;
  const candidate =
    typeof originHeader === 'string' && originHeader.length > 0
      ? originHeader
      : typeof refererHeader === 'string' && refererHeader.length > 0
        ? refererHeader
        : null;

  if (!candidate) return true;

  let candidateUrl: URL;
  try {
    candidateUrl = new URL(candidate);
  } catch {
    return false;
  }

  const allowedOrigins = new Set<string>();
  try {
    allowedOrigins.add(new URL(ctx.config.publicUrl).origin);
  } catch {
    // ignore malformed publicUrl
  }
  const host = req.headers.host;
  if (typeof host === 'string' && host.length > 0) {
    allowedOrigins.add(`http://${host}`);
    allowedOrigins.add(`https://${host}`);
  }

  return allowedOrigins.has(candidateUrl.origin);
}

function verifyCsrf(session: SessionUser, body: Record<string, unknown>): boolean {
  const provided = typeof body._csrf === 'string' ? body._csrf : '';
  if (!provided) return false;
  const expected = deriveCsrfToken(session.tokenHash);
  return timingSafeEqualHex(expected, provided);
}

function formatUtcDate(ms: number | null): string {
  if (!ms) return '—';
  const d = new Date(ms);
  if (Number.isNaN(d.getTime())) return '—';
  return d.toISOString().replace('T', ' ').slice(0, 16) + ' UTC';
}

function renderLandingPage(ctx: AppContext, signedInEmail: string | null): string {
  const { supportEmail, tvApkUrl, mobileApkUrl } = ctx.config;
  const plans = ctx.config.creem.plans;

  const planCardsHtml = plans
    .map((plan) => {
      const featuredClass = plan.featured ? ' featured' : '';
      const badge = plan.featured
        ? '<span class="badge badge-primary">Best Value</span>'
        : '<span class="badge badge-muted">Remote Relay</span>';
      const trialHtml = plan.trialNote
        ? `<p style="font-size:0.9rem;color:#15803d;font-weight:600;">${escapeHtml(plan.trialNote)}</p>`
        : '';
      const descHtml = plan.description
        ? `<p>${escapeHtml(plan.description)}</p>`
        : '';
      return `
      <div class="card${featuredClass}">
        ${badge}
        <h3 style="margin-top:0.65rem;">${escapeHtml(plan.name)}</h3>
        <div class="price">${escapeHtml(plan.price)} <span class="interval">/ ${escapeHtml(plan.interval)}</span></div>
        ${trialHtml}
        ${descHtml}
        <ul class="check-list">
          <li>Control your TVs from outside your home network</li>
          <li>Works across all bound TVs under one parent account</li>
          <li>Instant bonus time, lock/unlock, and schedule edits remotely</li>
          <li>Cancel anytime via Manage Subscription</li>
        </ul>
        <a href="/subscribe" class="btn btn-primary btn-block">Choose ${escapeHtml(plan.name)}</a>
      </div>`;
    })
    .join('\n');

  const body = `
  <section class="hero">
    <div class="hero-badges">
      <span class="pill">Android TV &amp; Google TV</span>
      <span class="pill">Free Local Network Control</span>
      <span class="pill">Privacy-First Architecture</span>
    </div>
    <h1>Simple, reliable screen-time limits for your family TV.</h1>
    <p class="lead">
      Set daily viewing schedules on Android TV, warn kids before time runs out, and lock the screen automatically.
      Control your TV for free over home Wi-Fi, or add an optional Remote Relay subscription to manage it from anywhere.
    </p>
    <div class="actions">
      <a href="#download" class="btn btn-primary">Download APKs</a>
      <a href="#pricing" class="btn btn-hero-ghost">View Pricing</a>
      <a href="/subscribe" class="btn btn-hero-ghost">Manage Subscription</a>
    </div>
  </section>

  <section id="features" class="section">
    <h2>Built for parents, engineered to stay out of the way</h2>
    <p class="section-sub">Your TV is the single source of truth—schedules and timers keep working even when offline.</p>
    <div class="grid grid-3">
      <div class="card">
        <h3>Flexible Daily Limits</h3>
        <p>Configure separate Monday–Sunday limits, set unlimited days, or block viewing entirely with a master switch.</p>
      </div>
      <div class="card">
        <h3>Gentle Warnings &amp; Hard Lock</h3>
        <p>Corner reminders at 5 minutes and 1 minute remaining. At zero, the TV mutes and shows a PIN-protected lock screen.</p>
      </div>
      <div class="card">
        <h3>Quick Bonus Minutes</h3>
        <p>Grant +5, +10, +15, or custom extra minutes from the Android parent app—or unlock directly on the TV with your PIN.</p>
      </div>
      <div class="card">
        <h3>Free Forever on Home Wi-Fi</h3>
        <p>On the same local network, the mobile app auto-discovers your TV via mDNS and connects directly with zero cloud dependency.</p>
      </div>
      <div class="card">
        <h3>Optional Remote Cloud Relay</h3>
        <p>Away from home? Subscribe to relay encrypted commands to your bound TVs over HTTPS and WebSocket with no router port forwarding.</p>
      </div>
      <div class="card">
        <h3>Data Minimization</h3>
        <p>Schedules and 30-day viewing history stay strictly on your TV. Our server only relays commands and caches the latest status for offline display.</p>
      </div>
    </div>
  </section>

  <section id="pricing" class="section">
    <h2>Clear, transparent pricing</h2>
    <p class="section-sub">Local Wi-Fi control is completely free. Remote Relay subscriptions are billed via Creem (our Merchant of Record) and can be canceled anytime.</p>
    <div class="grid grid-3">
      <div class="card">
        <span class="badge badge-success">Free Forever</span>
        <h3 style="margin-top:0.65rem;">Local Network (LAN)</h3>
        <div class="price">$0 <span class="interval">/ forever</span></div>
        <p>No account required. Direct control when your phone and TV are on the same Wi-Fi network.</p>
        <ul class="check-list">
          <li>All daily schedules, timers &amp; lock screen features</li>
          <li>Instant bonus time, lock/unlock &amp; 30-day history</li>
          <li>Auto-discovery on home Wi-Fi (mDNS)</li>
          <li>Zero data sent to any server</li>
        </ul>
        <a href="#download" class="btn btn-secondary btn-block">Download Free Apps</a>
      </div>
      ${planCardsHtml}
    </div>
  </section>

  <section id="download" class="section">
    <h2>Download TvRemoteLock</h2>
    <p class="section-sub">Install the TV app on your Android TV / Google TV device and the mobile companion app on your Android phone.</p>
    <div class="grid grid-2">
      <div class="card">
        <h3>1. TvRemoteLock for Android TV</h3>
        <p>Supports native Android TV &amp; Google TV (Android 6.0 / API 23 and above). Designed for remote control navigation.</p>
        <div class="actions" style="margin-top:1rem;">
          <a href="${escapeHtml(tvApkUrl)}" class="btn btn-primary">Download TV APK</a>
        </div>
      </div>
      <div class="card">
        <h3>2. TvRemoteLock Parent App (Android)</h3>
        <p>Manage schedules, grant extra time, lock/unlock TVs, and view 30-day usage history on LAN or remotely.</p>
        <div class="actions" style="margin-top:1rem;">
          <a href="${escapeHtml(mobileApkUrl)}" class="btn btn-primary">Download Mobile APK</a>
        </div>
      </div>
    </div>
  </section>

  <section id="setup" class="section">
    <h2>Quick setup guide</h2>
    <p class="section-sub">Up and running in a few minutes.</p>
    <div class="steps">
      <div class="step-card">
        <h3>Step 1: Install TV APK &amp; set your Parent PIN</h3>
        <p style="margin:0;color:var(--muted);">
          Sideload the TV APK onto your Android TV / Google TV (via USB drive, file manager, or <code class="inline">adb install tvremotelock-tv.apk</code>).
          Open the app and follow the wizard to create a 4–6 digit Parent PIN.
        </p>
      </div>
      <div class="step-card">
        <h3>Step 2: Enable the Accessibility Service</h3>
        <p style="margin:0 0 0.5rem;color:var(--muted);">
          TvRemoteLock uses Android's Accessibility Service solely to display the full-screen lock overlay and intercept remote keys while locked.
          It does not read screen contents or upload keystrokes. On Android 13+ TVs (or to enable automatic self-healing), grant permission once via ADB from a computer:
        </p>
        <pre class="code">adb connect &lt;TV_IP&gt;:5555
adb shell pm grant com.tvremotelock.tv android.permission.WRITE_SECURE_SETTINGS</pre>
        <p style="margin:0;color:var(--muted);font-size:0.9rem;">
          Alternatively, on Android 12 and below (or after enabling "Allow restricted settings" in App Info), enable TvRemoteLock directly in <em>Settings → Accessibility</em>.
        </p>
      </div>
      <div class="step-card">
        <h3>Step 3: Connect from your Android phone</h3>
        <p style="margin:0;color:var(--muted);">
          Install the Mobile APK on your phone. On the same Wi-Fi network, tap <strong>Add TV</strong> and enter your Parent PIN—free with no account required.
          To control your TV away from home, create an account in the app, enable <strong>Remote Control</strong> on your TV to get a 6-digit bind code, and subscribe at <a href="/subscribe">/subscribe</a>.
        </p>
      </div>
    </div>
  </section>

  <section class="card" style="background:var(--surface-alt);">
    <div class="meta-row">
      <div>
        <h3 style="margin-bottom:0.25rem;">Need help or have billing questions?</h3>
        <p style="margin:0;">Contact our support team at <a href="mailto:${escapeHtml(supportEmail)}">${escapeHtml(supportEmail)}</a>. We respond within 3 business days.</p>
      </div>
      <div class="actions">
        <a href="/privacy" class="btn btn-secondary btn-sm">Privacy Policy</a>
        <a href="/terms" class="btn btn-secondary btn-sm">Terms of Service</a>
      </div>
    </div>
  </section>`;

  return layout({
    title: 'TvRemoteLock — Screen-Time Control for Android TV & Google TV',
    description:
      'Set daily viewing limits on Android TV & Google TV. Free local Wi-Fi control with optional Remote Relay subscription.',
    supportEmail,
    signedInEmail,
    activeNav: 'home',
    body,
  });
}

function renderPrivacyPage(ctx: AppContext, signedInEmail: string | null): string {
  const { supportEmail } = ctx.config;
  const body = `
  <article class="prose narrow">
    <h1>Privacy Policy</h1>
    <p><em>Effective Date: December 2026</em></p>
    <p>
      TvRemoteLock is designed with strict data minimization. This Privacy Policy explains what information is collected when you use our optional Remote Relay service and website, and how it is protected.
    </p>

    <h2>1. Local Network (LAN) Mode</h2>
    <p>
      If you use TvRemoteLock exclusively on your home Wi-Fi network without creating an account, <strong>zero data is transmitted to or stored on our servers</strong>. All schedules, timers, PIN hashes, and 30-day viewing histories remain strictly on your TV and your local phone.
    </p>

    <h2>2. Data Collected for Remote Relay Accounts</h2>
    <p>When you create an account and bind a TV for remote access, our server stores only the minimum data required to authenticate you and relay commands:</p>
    <ul>
      <li><strong>Account credentials:</strong> Your email address and a salted cryptographic password hash (<code class="inline">scrypt</code>). We never store plaintext passwords.</li>
      <li><strong>Device identity:</strong> Your TV's generated <code class="inline">deviceId</code>, hashed device secret, device display name, app version, binding timestamp, and last-seen timestamp.</li>
      <li><strong>Cached latest TV status:</strong> The most recent status snapshot pushed by your TV (including today's date, today's watch duration, remaining quota, lock state, and protection status) so the mobile app can display status when your TV is offline.</li>
      <li><strong>Subscription metadata:</strong> Your Creem customer ID, subscription ID, subscription status, and current billing period end date.</li>
    </ul>

    <h2>3. Data We Do NOT Store</h2>
    <ul>
      <li>We do <strong>not</strong> store your weekly viewing rules or historical daily usage logs on our servers.</li>
      <li>We do <strong>not</strong> store your TV's Parent PIN on our servers.</li>
      <li>We do <strong>not</strong> read screen contents, watch video streams, or collect analytics/advertising profiles.</li>
    </ul>

    <h2>4. Payment Processing (Creem)</h2>
    <p>
      Subscriptions are processed by <strong>Creem</strong>, acting as Merchant of Record. Payment card numbers, billing addresses, and tax documents are collected and processed directly by Creem under Creem's privacy policy. TvRemoteLock never sees or stores your payment card details.
    </p>

    <h2>5. Cookies</h2>
    <p>
      Our website uses a single strictly necessary <code class="inline">HttpOnly</code> session cookie (<code class="inline">tvrl_session</code>) when you sign in to manage your subscription. We do not use third-party tracking or advertising cookies.
    </p>

    <h2>6. Account &amp; Data Deletion</h2>
    <p>
      You may permanently delete your account at any time from the TvRemoteLock mobile app (after canceling any active subscription in the <em>Manage Subscription</em> portal). Deleting your account immediately removes your user record and active sessions, unbinds all associated TVs, clears all cached TV status snapshots, and sends an unbind notification to any connected TVs.
    </p>

    <h2>7. Contact Us</h2>
    <p>
      For privacy inquiries or data deletion assistance, email us at
      <a href="mailto:${escapeHtml(supportEmail)}">${escapeHtml(supportEmail)}</a>.
    </p>
  </article>`;

  return layout({
    title: 'Privacy Policy — TvRemoteLock',
    supportEmail,
    signedInEmail,
    activeNav: 'privacy',
    body,
  });
}

function renderTermsPage(ctx: AppContext, signedInEmail: string | null): string {
  const { supportEmail } = ctx.config;
  const body = `
  <article class="prose narrow">
    <h1>Terms of Service</h1>
    <p><em>Effective Date: December 2026</em></p>
    <p>
      By using the TvRemoteLock applications, relay service, or website, you agree to these Terms of Service.
    </p>

    <h2>1. Service Scope</h2>
    <ul>
      <li><strong>Local Network (LAN) Control:</strong> Direct control between the Android mobile app and Android TV app on the same local network is provided free of charge without an account.</li>
      <li><strong>Remote Relay Subscription:</strong> Paid subscriptions grant remote access to your bound TVs over the internet via our relay server. One active subscription covers all TVs bound to your account.</li>
    </ul>

    <h2>2. Subscriptions, Renewal &amp; Cancellation</h2>
    <p>
      Remote Relay subscriptions are billed on a recurring basis (monthly or yearly, depending on the plan selected) through <strong>Creem</strong>, our Merchant of Record. Subscriptions automatically renew at the end of each billing cycle unless canceled beforehand.
    </p>
    <p>
      You can cancel your subscription, update your payment method, or download invoices at any time by signing in at <a href="/subscribe">/subscribe</a> and clicking <strong>Manage Subscription</strong>. After canceling, your remote relay access remains active through the end of the current paid period. Local Wi-Fi control and TV-side schedules continue working even without an active subscription.
    </p>

    <h2>3. Refunds &amp; Disputes</h2>
    <p>
      If you experience a billing issue or wish to request a refund within 14 days of purchase, please contact <a href="mailto:${escapeHtml(supportEmail)}">${escapeHtml(supportEmail)}</a> with your account email. Refunds are processed via Creem. When a subscription is refunded or disputed, Remote Relay access is revoked immediately.
    </p>

    <h2>4. Device Compatibility &amp; Availability</h2>
    <p>
      TvRemoteLock is designed for native Android TV and Google TV devices (Android 6.0 / API 23 or newer) and Android mobile phones. The lock screen overlay requires Android's Accessibility Service to be enabled on the TV. While we strive for high relay availability, occasional maintenance or network interruptions may occur; local timers and locks on the TV continue operating independently during outages.
    </p>

    <h2>5. Acceptable Use</h2>
    <p>
      You agree not to abuse, overload, reverse-engineer the hosted relay infrastructure, or attempt unauthorized access to other users' accounts or devices. We reserve the right to rate-limit or suspend accounts that violate these terms.
    </p>

    <h2>6. Contact &amp; Support</h2>
    <p>
      Questions about these terms or your subscription? Email
      <a href="mailto:${escapeHtml(supportEmail)}">${escapeHtml(supportEmail)}</a>. We respond to customer inquiries within 3 business days.
    </p>
  </article>`;

  return layout({
    title: 'Terms of Service — TvRemoteLock',
    supportEmail,
    signedInEmail,
    activeNav: 'terms',
    body,
  });
}

function renderLoginPage(
  ctx: AppContext,
  opts: { email?: string; error?: string },
): string {
  const errorBanner = opts.error
    ? `<div class="alert alert-error" role="alert">${escapeHtml(opts.error)}</div>`
    : '';

  const body = `
  <div class="narrow" style="max-width:440px;">
    <div class="card">
      <h1 style="margin:0 0 0.35rem;font-size:1.6rem;">Sign in</h1>
      <p style="margin:0 0 1.25rem;color:var(--muted);">Sign in with your TvRemoteLock account to manage your Remote Relay subscription.</p>
      ${errorBanner}
      <form method="POST" action="/login">
        <div class="form-group">
          <label for="email">Email address</label>
          <input id="email" name="email" type="email" autocomplete="email" required value="${escapeHtml(opts.email ?? '')}" placeholder="parent@example.com">
        </div>
        <div class="form-group">
          <label for="password">Password</label>
          <input id="password" name="password" type="password" autocomplete="current-password" required minlength="8" placeholder="At least 8 characters">
        </div>
        <button type="submit" class="btn btn-primary btn-block">Sign in</button>
      </form>
      <hr style="border:none;border-top:1px solid var(--border);margin:1.5rem 0 1rem;">
      <p style="font-size:0.9rem;color:var(--muted);margin:0;">
        Don't have an account yet? Create one directly inside the <a href="/#download">TvRemoteLock mobile app</a>, then tap <strong>Subscribe</strong> to open this page automatically.
      </p>
    </div>
  </div>`;

  return layout({
    title: 'Sign In — TvRemoteLock',
    supportEmail: ctx.config.supportEmail,
    signedInEmail: null,
    activeNav: 'login',
    body,
  });
}

function renderSubscribePage(
  ctx: AppContext,
  user: UserAccountRow,
  csrfToken: string,
  errorMsg?: string,
): string {
  const active = isSubscriptionActive(user.subscription_status, user.current_period_end);
  const cancelScheduled = isCancelScheduled(user.subscription_status);

  let statusBadge = '<span class="badge badge-muted">Inactive</span>';
  let statusSummary = 'No active Remote Relay subscription.';
  if (active && cancelScheduled) {
    statusBadge = '<span class="badge badge-warn">Canceled (Active Until Period End)</span>';
    statusSummary = `Your subscription will end after ${formatUtcDate(user.current_period_end)}.`;
  } else if (active && user.subscription_status === 'trialing') {
    statusBadge = '<span class="badge badge-success">Trialing</span>';
    statusSummary = `Your trial period ends on ${formatUtcDate(user.current_period_end)}.`;
  } else if (active) {
    statusBadge = '<span class="badge badge-success">Active</span>';
    statusSummary = `Current billing period ends on ${formatUtcDate(user.current_period_end)}.`;
  } else if (user.subscription_status === 'refunded') {
    statusBadge = '<span class="badge badge-muted">Refunded</span>';
    statusSummary = 'Your previous subscription was refunded and is no longer active.';
  } else if (user.subscription_status === 'disputed') {
    statusBadge = '<span class="badge badge-muted">Disputed</span>';
    statusSummary = 'Your previous subscription is inactive due to a payment dispute.';
  }

  const errorBanner = errorMsg
    ? `<div class="alert alert-error" role="alert">${escapeHtml(errorMsg)}</div>`
    : '';

  const manageSection = user.creem_customer_id
    ? `
      <form method="POST" action="/subscribe/manage" style="margin:0;">
        <input type="hidden" name="_csrf" value="${escapeHtml(csrfToken)}">
        <button type="submit" class="btn btn-secondary">Manage Subscription</button>
      </form>`
    : '';

  const plansHtml = ctx.config.creem.plans
    .map((plan) => {
      const featuredClass = plan.featured ? ' featured' : '';
      const badge = plan.featured
        ? '<span class="badge badge-primary">Best Value</span>'
        : '<span class="badge badge-muted">Remote Relay</span>';
      const trialHtml = plan.trialNote
        ? `<p style="font-size:0.9rem;color:#15803d;font-weight:600;">${escapeHtml(plan.trialNote)}</p>`
        : '';
      const descHtml = plan.description ? `<p>${escapeHtml(plan.description)}</p>` : '';
      return `
      <div class="card${featuredClass}">
        ${badge}
        <h3 style="margin-top:0.65rem;">${escapeHtml(plan.name)}</h3>
        <div class="price">${escapeHtml(plan.price)} <span class="interval">/ ${escapeHtml(plan.interval)}</span></div>
        ${trialHtml}
        ${descHtml}
        <form method="POST" action="/subscribe/checkout" style="margin-top:1rem;">
          <input type="hidden" name="_csrf" value="${escapeHtml(csrfToken)}">
          <input type="hidden" name="productId" value="${escapeHtml(plan.productId)}">
          <button type="submit" class="btn btn-primary btn-block">Subscribe</button>
        </form>
      </div>`;
    })
    .join('\n');

  const body = `
  <div class="narrow" style="max-width:860px;">
    ${errorBanner}
    <div class="card" style="margin-bottom:2rem;">
      <div class="meta-row">
        <div>
          <p style="margin:0 0 0.25rem;font-size:0.88rem;color:var(--muted);">Signed in as</p>
          <h1 style="margin:0 0 0.5rem;font-size:1.45rem;">${escapeHtml(user.email)}</h1>
          <div style="margin-bottom:0.5rem;">${statusBadge}</div>
          <p style="margin:0;color:var(--muted);">${escapeHtml(statusSummary)}</p>
        </div>
        <div class="actions">
          ${manageSection}
          <form method="POST" action="/logout" style="margin:0;">
            <input type="hidden" name="_csrf" value="${escapeHtml(csrfToken)}">
            <button type="submit" class="btn btn-secondary">Sign Out</button>
          </form>
        </div>
      </div>
    </div>

    <section class="section" style="margin-bottom:1.5rem;">
      <h2>Remote Relay Plans</h2>
      <p class="section-sub">
        Checkout is handled securely by Creem. Your subscription covers all TVs bound to <strong>${escapeHtml(user.email)}</strong>.
      </p>
      <div class="grid grid-2">
        ${plansHtml}
      </div>
    </section>

    <p style="font-size:0.9rem;color:var(--muted);">
      Need to cancel, update your card, or download an invoice? Use the <strong>Manage Subscription</strong> button above once subscribed, or email
      <a href="mailto:${escapeHtml(ctx.config.supportEmail)}">${escapeHtml(ctx.config.supportEmail)}</a>.
    </p>
  </div>`;

  return layout({
    title: 'Subscription — TvRemoteLock',
    supportEmail: ctx.config.supportEmail,
    signedInEmail: user.email,
    activeNav: 'subscribe',
    body,
  });
}

function renderSubscribeDonePage(ctx: AppContext, signedInEmail: string | null): string {
  const body = `
  <div class="narrow" style="max-width:560px;">
    <div class="card" style="text-align:center;padding:2.25rem 1.75rem;">
      <div class="badge badge-success" style="margin-bottom:1rem;">Payment Received</div>
      <h1 style="margin:0 0 0.75rem;font-size:1.75rem;">Thank you for subscribing!</h1>
      <p style="color:var(--muted);margin-bottom:1.25rem;">
        Your payment is complete. Your Remote Relay subscription usually activates within a few seconds as Creem confirms the transaction.
      </p>
      <div class="alert alert-info" style="text-align:left;">
        <strong>Next step:</strong> Switch back to the <strong>TvRemoteLock</strong> mobile app. The app will automatically refresh your subscription status so you can control your bound TVs from anywhere.
      </div>
      <div class="actions" style="justify-content:center;margin-top:1.5rem;">
        <a href="/subscribe" class="btn btn-primary">View Subscription Status</a>
        <a href="/" class="btn btn-secondary">Back to Home</a>
      </div>
    </div>
  </div>`;

  return layout({
    title: 'Thank You — TvRemoteLock',
    supportEmail: ctx.config.supportEmail,
    signedInEmail,
    activeNav: 'subscribe',
    body,
  });
}

const LOGIN_ERROR_MESSAGES: Record<string, string> = {
  ticket_expired: 'Your one-time sign-in link has expired or was already used. Please sign in below.',
};

const SUBSCRIBE_ERROR_MESSAGES: Record<string, string> = {
  invalid_plan: 'Selected subscription plan is no longer available.',
  checkout_failed: 'Unable to start checkout right now. Please try again or contact support.',
  no_subscription: 'No billing profile is linked to this account yet.',
  portal_failed: 'Unable to open the billing portal right now. Please try again later.',
};

// Server-rendered web pages + /health, see docs/implementation.md sections 7.3 & 8.2
export function webRoutes(ctx: AppContext): FastifyPluginAsync {
  return async (app) => {
    app.get('/health', async (_req, reply) => reply.code(200).send({ ok: true }));

    app.get('/', async (req, reply) => {
      const session = resolveSession(ctx.db, req);
      return applyHtmlHeaders(reply).send(renderLandingPage(ctx, session?.email ?? null));
    });

    app.get('/privacy', async (req, reply) => {
      const session = resolveSession(ctx.db, req);
      return applyHtmlHeaders(reply).send(renderPrivacyPage(ctx, session?.email ?? null));
    });

    app.get('/terms', async (req, reply) => {
      const session = resolveSession(ctx.db, req);
      return applyHtmlHeaders(reply).send(renderTermsPage(ctx, session?.email ?? null));
    });

    app.get<{ Querystring: { error?: string } }>('/login', async (req, reply) => {
      const session = resolveSession(ctx.db, req);
      if (session) {
        return reply.redirect('/subscribe', 303);
      }
      const errorKey = typeof req.query.error === 'string' ? req.query.error : '';
      const error = LOGIN_ERROR_MESSAGES[errorKey];
      return applyHtmlHeaders(reply, true).send(renderLoginPage(ctx, { error }));
    });

    app.post('/login', async (req, reply) => {
      if (!isSameOrigin(ctx, req)) {
        return applyHtmlHeaders(reply, true)
          .code(403)
          .send(renderLoginPage(ctx, { error: 'Cross-origin request rejected.' }));
      }

      const body = (req.body ?? {}) as Record<string, unknown>;
      const rawEmail = typeof body.email === 'string' ? body.email.trim() : '';

      if (!ctx.rateLimiters.auth.take(req.ip)) {
        return applyHtmlHeaders(reply, true)
          .code(429)
          .send(
            renderLoginPage(ctx, {
              email: rawEmail,
              error: 'Too many sign-in attempts. Please wait a minute and try again.',
            }),
          );
      }

      const email = normalizeEmail(rawEmail);
      const password = typeof body.password === 'string' ? body.password : '';

      if (!email || password.length === 0) {
        return applyHtmlHeaders(reply, true)
          .code(400)
          .send(
            renderLoginPage(ctx, {
              email: rawEmail,
              error: 'Please enter a valid email address and password.',
            }),
          );
      }

      const user = ctx.db
        .prepare('SELECT * FROM users WHERE email = ?')
        .get(email) as UserAccountRow | undefined;

      const valid = user ? await verifyPassword(password, user.password_hash) : false;
      if (!user || !valid) {
        return applyHtmlHeaders(reply, true)
          .code(401)
          .send(
            renderLoginPage(ctx, {
              email: rawEmail,
              error: 'Invalid email or password.',
            }),
          );
      }

      const session = createSession(ctx.db, user.id);
      setSessionCookie(reply, session.token, ctx.config.cookieSecure);
      return reply.redirect('/subscribe', 303);
    });

    app.post('/logout', async (req, reply) => {
      if (!isSameOrigin(ctx, req)) {
        return reply.code(403).send('Forbidden');
      }
      const session = resolveSession(ctx.db, req);
      if (session) {
        const body = (req.body ?? {}) as Record<string, unknown>;
        if (!verifyCsrf(session, body)) {
          return reply.code(403).send('Invalid CSRF token');
        }
        deleteSession(ctx.db, session.tokenHash);
      }
      clearSessionCookie(reply, ctx.config.cookieSecure);
      return reply.redirect('/login', 303);
    });

    app.get<{ Querystring: { ticket?: string; error?: string } }>(
      '/subscribe',
      async (req, reply) => {
        const rawTicket = typeof req.query.ticket === 'string' ? req.query.ticket : '';
        if (rawTicket.length > 0) {
          const userId = consumeWebTicket(ctx.db, rawTicket);
          if (userId !== null) {
            const newSession = createSession(ctx.db, userId);
            setSessionCookie(reply, newSession.token, ctx.config.cookieSecure);
            // Redirect to strip one-time ticket from URL and prevent Referer leakage
            return reply.redirect('/subscribe', 303);
          }
          const existingSession = resolveSession(ctx.db, req);
          if (existingSession) {
            return reply.redirect('/subscribe', 303);
          }
          return reply.redirect('/login?error=ticket_expired', 303);
        }

        const session = resolveSession(ctx.db, req);
        if (!session) {
          return reply.redirect('/login', 303);
        }

        const user = ctx.db
          .prepare('SELECT * FROM users WHERE id = ?')
          .get(session.userId) as UserAccountRow | undefined;

        if (!user) {
          clearSessionCookie(reply, ctx.config.cookieSecure);
          return reply.redirect('/login', 303);
        }

        const csrfToken = deriveCsrfToken(session.tokenHash);
        const errorKey = typeof req.query.error === 'string' ? req.query.error : '';
        const errorMsg = SUBSCRIBE_ERROR_MESSAGES[errorKey];

        return applyHtmlHeaders(reply, true).send(
          renderSubscribePage(ctx, user, csrfToken, errorMsg),
        );
      },
    );

    app.post('/subscribe/checkout', async (req, reply) => {
      if (!isSameOrigin(ctx, req)) {
        return reply.code(403).send('Forbidden');
      }
      const session = resolveSession(ctx.db, req);
      if (!session) {
        return reply.redirect('/login', 303);
      }

      const body = (req.body ?? {}) as Record<string, unknown>;
      if (!verifyCsrf(session, body)) {
        return reply.code(403).send('Invalid CSRF token');
      }

      const productId = typeof body.productId === 'string' ? body.productId.trim() : '';
      const plan = ctx.config.creem.plans.find((p) => p.productId === productId);
      if (!plan) {
        return reply.redirect('/subscribe?error=invalid_plan', 303);
      }

      try {
        const successUrl = `${ctx.config.publicUrl}/subscribe/done`;
        const checkoutUrl = await ctx.billing.createCheckoutUrl(
          session.userId,
          plan.productId,
          successUrl,
          session.email,
        );
        return reply.redirect(checkoutUrl, 303);
      } catch (err) {
        req.log.error({ err, userId: session.userId, productId }, 'Creem checkout creation failed');
        return reply.redirect('/subscribe?error=checkout_failed', 303);
      }
    });

    app.post('/subscribe/manage', async (req, reply) => {
      if (!isSameOrigin(ctx, req)) {
        return reply.code(403).send('Forbidden');
      }
      const session = resolveSession(ctx.db, req);
      if (!session) {
        return reply.redirect('/login', 303);
      }

      const body = (req.body ?? {}) as Record<string, unknown>;
      if (!verifyCsrf(session, body)) {
        return reply.code(403).send('Invalid CSRF token');
      }

      const user = ctx.db
        .prepare('SELECT creem_customer_id FROM users WHERE id = ?')
        .get(session.userId) as { creem_customer_id: string | null } | undefined;

      if (!user?.creem_customer_id) {
        return reply.redirect('/subscribe?error=no_subscription', 303);
      }

      try {
        const portalUrl = await ctx.billing.createCustomerPortalUrl(user.creem_customer_id);
        return reply.redirect(portalUrl, 303);
      } catch (err) {
        req.log.error({ err, userId: session.userId }, 'Creem customer portal creation failed');
        return reply.redirect('/subscribe?error=portal_failed', 303);
      }
    });

    app.get('/subscribe/done', async (req, reply) => {
      const session = resolveSession(ctx.db, req);
      return applyHtmlHeaders(reply, true).send(
        renderSubscribeDonePage(ctx, session?.email ?? null),
      );
    });
  };
}
