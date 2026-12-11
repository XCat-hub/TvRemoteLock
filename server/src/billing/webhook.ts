import type { FastifyPluginAsync } from 'fastify';
import type { AppContext } from '../app.js';
import { recordWebhookEvent } from '../db/index.js';
import type { ParsedWebhookEvent } from './creem.js';

interface UserMatchRow {
  id: number;
}

function findUserForEvent(ctx: AppContext, event: ParsedWebhookEvent): UserMatchRow | undefined {
  if (event.userId !== undefined) {
    const byId = ctx.db
      .prepare('SELECT id FROM users WHERE id = ?')
      .get(event.userId) as UserMatchRow | undefined;
    if (byId) return byId;
  }
  if (event.creemSubscriptionId) {
    const bySub = ctx.db
      .prepare('SELECT id FROM users WHERE creem_subscription_id = ?')
      .get(event.creemSubscriptionId) as UserMatchRow | undefined;
    if (bySub) return bySub;
  }
  if (event.creemCustomerId) {
    const byCust = ctx.db
      .prepare('SELECT id FROM users WHERE creem_customer_id = ?')
      .get(event.creemCustomerId) as UserMatchRow | undefined;
    if (byCust) return byCust;
  }
  return undefined;
}

/**
 * Creem webhook endpoint: POST /api/webhooks/creem.
 * Preserves exact raw request bytes for HMAC-SHA256 signature verification.
 *
 * See docs/implementation.md section 7.6.
 */
export function webhookRoutes(ctx: AppContext): FastifyPluginAsync {
  return async (app) => {
    app.addContentTypeParser('application/json', { parseAs: 'buffer' }, (_req, body, done) => {
      done(null, body);
    });

    app.post('/api/webhooks/creem', async (req, reply) => {
      const rawBody = Buffer.isBuffer(req.body)
        ? req.body
        : typeof req.body === 'string'
          ? Buffer.from(req.body, 'utf8')
          : Buffer.alloc(0);

      const sigHeader = req.headers['creem-signature'];
      const signature = Array.isArray(sigHeader) ? sigHeader[0] : sigHeader;

      if (!ctx.billing.verifyWebhookSignature(rawBody, signature)) {
        return reply.code(401).send({
          error: 'unauthorized',
          message: 'Invalid webhook signature',
        });
      }

      let payload: unknown;
      try {
        payload = JSON.parse(rawBody.toString('utf8'));
      } catch {
        return reply.code(400).send({
          error: 'invalid_argument',
          message: 'Invalid JSON payload',
        });
      }

      const event = ctx.billing.parseWebhookEvent(payload);
      if (!event) {
        return reply.code(200).send({ ok: true, ignored: true });
      }

      const applyEvent = ctx.db.transaction(() => {
        if (event.eventId) {
          const isNew = recordWebhookEvent(ctx.db, event.eventId, event.eventType);
          if (!isNew) {
            return { duplicate: true };
          }
        }

        const user = findUserForEvent(ctx, event);
        if (!user) {
          req.log.warn(
            {
              eventType: event.eventType,
              eventId: event.eventId,
              userId: event.userId,
              creemCustomerId: event.creemCustomerId,
              creemSubscriptionId: event.creemSubscriptionId,
            },
            'Creem webhook received for unknown user',
          );
          return { duplicate: false };
        }

        ctx.db
          .prepare(
            `UPDATE users
             SET creem_customer_id     = COALESCE(?, creem_customer_id),
                 creem_subscription_id = COALESCE(?, creem_subscription_id),
                 subscription_status   = COALESCE(?, subscription_status),
                 current_period_end    = COALESCE(?, current_period_end)
             WHERE id = ?`,
          )
          .run(
            event.creemCustomerId ?? null,
            event.creemSubscriptionId ?? null,
            event.status ?? null,
            event.currentPeriodEndMs ?? null,
            user.id,
          );

        return { duplicate: false };
      });

      const result = applyEvent();
      return reply.code(200).send({ ok: true, ...(result.duplicate ? { duplicate: true } : {}) });
    });
  };
}
