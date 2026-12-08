import type { FastifyPluginAsync } from 'fastify';
import type { AppContext } from '../app.js';

/** Creem 通知接口 /api/webhooks/creem，见 docs/implementation.md 7.6。 */
export function webhookRoutes(ctx: AppContext): FastifyPluginAsync {
  return async (app) => {
    // 签名要对请求原文计算，因此在本插件内把 JSON 按字符串接收
    app.addContentTypeParser('application/json', { parseAs: 'string' }, (_req, body, done) => {
      done(null, body);
    });

    app.post('/api/webhooks/creem', async (req, reply) => {
      const raw = typeof req.body === 'string' ? req.body : '';
      const sig = req.headers['creem-signature'];
      if (!ctx.billing.verifySignature(raw, Array.isArray(sig) ? sig[0] : sig)) {
        return reply.code(401).send({ error: 'unauthorized', message: 'Bad signature' });
      }
      // TODO(阶段 3): 解析通知并更新用户表，重复到达时结果不变
      return reply.code(200).send({ ok: true });
    });
  };
}
