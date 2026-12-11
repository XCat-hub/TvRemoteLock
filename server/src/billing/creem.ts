import crypto from 'node:crypto';
import type { Config } from '../config.js';
import type { SubscriptionStatus } from './subscription.js';

export interface ParsedWebhookEvent {
  eventId?: string;
  eventType: string;
  userId?: number;
  creemCustomerId?: string;
  creemSubscriptionId?: string;
  status?: SubscriptionStatus;
  currentPeriodEndMs?: number;
}

export type FetchLike = typeof fetch;

function asRecord(value: unknown): Record<string, unknown> | null {
  return value && typeof value === 'object' && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : null;
}

function asNonEmptyString(value: unknown): string | undefined {
  return typeof value === 'string' && value.trim().length > 0 ? value.trim() : undefined;
}

function parsePositiveInt(value: unknown): number | undefined {
  if (typeof value === 'number' && Number.isInteger(value) && value > 0) return value;
  if (typeof value === 'string' && /^\d+$/.test(value.trim())) {
    const n = Number(value.trim());
    return Number.isSafeInteger(n) && n > 0 ? n : undefined;
  }
  return undefined;
}

function parseTimestampMs(value: unknown): number | undefined {
  if (typeof value === 'number' && Number.isFinite(value) && value > 0) {
    // Support both Unix seconds (< 1e12) and milliseconds (>= 1e12)
    return value < 1_000_000_000_000 ? Math.round(value * 1000) : Math.round(value);
  }
  if (typeof value === 'string' && value.trim().length > 0) {
    const numeric = Number(value.trim());
    if (Number.isFinite(numeric) && numeric > 0) {
      return numeric < 1_000_000_000_000 ? Math.round(numeric * 1000) : Math.round(numeric);
    }
    const parsed = Date.parse(value.trim());
    if (!Number.isNaN(parsed) && parsed > 0) return parsed;
  }
  return undefined;
}

function normalizeSubscriptionStatus(raw: unknown): SubscriptionStatus | undefined {
  const s = asNonEmptyString(raw)?.toLowerCase();
  if (!s) return undefined;
  switch (s) {
    case 'active':
    case 'paid':
      return 'active';
    case 'trialing':
      return 'trialing';
    case 'scheduled_cancel':
      return 'scheduled_cancel';
    case 'canceled':
    case 'cancelled':
      return 'canceled';
    case 'expired':
      return 'expired';
    case 'unpaid':
    case 'past_due':
      return 'unpaid';
    case 'paused':
      return 'paused';
    case 'refunded':
      return 'refunded';
    case 'disputed':
      return 'disputed';
    case 'invalid':
      return 'invalid';
    default:
      return undefined;
  }
}

function extractId(value: unknown): string | undefined {
  const str = asNonEmptyString(value);
  if (str) return str;
  const obj = asRecord(value);
  return obj ? asNonEmptyString(obj.id) : undefined;
}

function extractUserId(obj: Record<string, unknown>): number | undefined {
  const candidates = [
    asRecord(obj.metadata),
    asRecord(asRecord(obj.subscription)?.metadata),
    asRecord(asRecord(obj.order)?.metadata),
  ];
  for (const meta of candidates) {
    if (!meta) continue;
    const uid = parsePositiveInt(meta.userId ?? meta.user_id);
    if (uid !== undefined) return uid;
  }
  return undefined;
}

/**
 * Payment provider adapter isolated from the rest of the server.
 * Provides only 3 business capabilities (plus webhook signature verification):
 *   1. createCheckoutUrl
 *   2. createCustomerPortalUrl
 *   3. parseWebhookEvent
 *
 * See docs/implementation.md section 7.6.
 */
export class CreemBilling {
  constructor(
    private readonly cfg: Config['creem'],
    private readonly fetchImpl: FetchLike = fetch,
  ) {}

  /** Verify `creem-signature` header using HMAC-SHA256 over the raw request body. */
  verifyWebhookSignature(rawBody: string | Buffer, signature: string | undefined): boolean {
    if (!signature || !this.cfg.webhookSecret) return false;
    const expected = crypto
      .createHmac('sha256', this.cfg.webhookSecret)
      .update(rawBody)
      .digest('hex');
    const provided = signature.trim().toLowerCase();
    const a = Buffer.from(expected, 'utf8');
    const b = Buffer.from(provided, 'utf8');
    return a.length === b.length && crypto.timingSafeEqual(a, b);
  }

  /** Create a Creem checkout session and return the hosted checkout URL. */
  async createCheckoutUrl(
    userId: number,
    productId: string,
    successUrl: string,
    customerEmail?: string,
  ): Promise<string> {
    if (!this.cfg.apiKey) {
      throw new Error('Creem API key is not configured');
    }

    const payload: Record<string, unknown> = {
      product_id: productId,
      success_url: successUrl,
      metadata: {
        userId: String(userId),
      },
    };
    if (customerEmail) {
      payload.customer = { email: customerEmail };
    }

    const res = await this.fetchImpl(`${this.cfg.apiUrl}/v1/checkouts`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'x-api-key': this.cfg.apiKey,
      },
      body: JSON.stringify(payload),
    });

    if (!res.ok) {
      const text = await res.text().catch(() => '');
      throw new Error(`Creem checkout creation failed (${res.status}): ${text}`);
    }

    const data = asRecord(await res.json());
    const checkoutUrl = asNonEmptyString(data?.checkout_url ?? data?.url);
    if (!checkoutUrl) {
      throw new Error('Creem checkout response missing checkout_url');
    }
    return checkoutUrl;
  }

  /** Request a Creem customer billing portal link for managing/canceling subscriptions. */
  async createCustomerPortalUrl(creemCustomerId: string): Promise<string> {
    if (!this.cfg.apiKey) {
      throw new Error('Creem API key is not configured');
    }

    const res = await this.fetchImpl(`${this.cfg.apiUrl}/v1/customers/billing`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'x-api-key': this.cfg.apiKey,
      },
      body: JSON.stringify({
        customer_id: creemCustomerId,
      }),
    });

    if (!res.ok) {
      const text = await res.text().catch(() => '');
      throw new Error(`Creem customer portal creation failed (${res.status}): ${text}`);
    }

    const data = asRecord(await res.json());
    const portalUrl = asNonEmptyString(
      data?.customer_portal_link ?? data?.portal_url ?? data?.url,
    );
    if (!portalUrl) {
      throw new Error('Creem billing portal response missing customer_portal_link');
    }
    return portalUrl;
  }

  /**
   * Parse a verified Creem webhook payload into a normalized user subscription update.
   * Returns null for unrecognized or irrelevant event types.
   */
  parseWebhookEvent(payload: unknown): ParsedWebhookEvent | null {
    const root = asRecord(payload);
    if (!root) return null;

    const eventType = asNonEmptyString(root.eventType ?? root.event_type ?? root.type);
    if (!eventType) return null;

    const eventId = asNonEmptyString(root.id);
    const obj = asRecord(root.object ?? root.data) ?? {};
    const subObj = asRecord(obj.subscription);

    if (eventType === 'checkout.completed') {
      const userId = extractUserId(obj);
      const creemCustomerId = extractId(obj.customer ?? obj.customer_id ?? subObj?.customer);
      const creemSubscriptionId = extractId(obj.subscription ?? obj.subscription_id);
      const status = normalizeSubscriptionStatus(subObj?.status);
      const currentPeriodEndMs = parseTimestampMs(
        subObj?.current_period_end_date ?? subObj?.current_period_end,
      );

      return {
        eventId,
        eventType,
        userId,
        creemCustomerId,
        creemSubscriptionId,
        status,
        currentPeriodEndMs,
      };
    }

    if (eventType.startsWith('subscription.')) {
      const userId = extractUserId(obj);
      const creemCustomerId = extractId(obj.customer ?? obj.customer_id);
      const creemSubscriptionId = extractId(obj.id ?? obj.subscription_id ?? obj.subscription);
      const currentPeriodEndMs = parseTimestampMs(
        obj.current_period_end_date ??
          obj.current_period_end ??
          subObj?.current_period_end_date ??
          subObj?.current_period_end,
      );

      let status: SubscriptionStatus | undefined;
      switch (eventType) {
        case 'subscription.active':
        case 'subscription.paid':
          status = normalizeSubscriptionStatus(obj.status) ?? 'active';
          break;
        case 'subscription.trialing':
          status = 'trialing';
          break;
        case 'subscription.scheduled_cancel':
          status = 'scheduled_cancel';
          break;
        case 'subscription.canceled':
        case 'subscription.cancelled':
          status = 'canceled';
          break;
        case 'subscription.expired':
          status = 'expired';
          break;
        case 'subscription.paused':
          status = 'paused';
          break;
        case 'subscription.unpaid':
        case 'subscription.past_due':
          status = 'unpaid';
          break;
        default:
          status = normalizeSubscriptionStatus(obj.status);
          break;
      }

      return {
        eventId,
        eventType,
        userId,
        creemCustomerId,
        creemSubscriptionId,
        status,
        currentPeriodEndMs,
      };
    }

    if (eventType === 'refund.created') {
      return {
        eventId,
        eventType,
        userId: extractUserId(obj),
        creemCustomerId: extractId(obj.customer ?? obj.customer_id ?? subObj?.customer),
        creemSubscriptionId: extractId(obj.subscription ?? obj.subscription_id),
        status: 'refunded',
      };
    }

    if (eventType === 'dispute.created') {
      return {
        eventId,
        eventType,
        userId: extractUserId(obj),
        creemCustomerId: extractId(obj.customer ?? obj.customer_id ?? subObj?.customer),
        creemSubscriptionId: extractId(obj.subscription ?? obj.subscription_id),
        status: 'disputed',
      };
    }

    return null;
  }
}
