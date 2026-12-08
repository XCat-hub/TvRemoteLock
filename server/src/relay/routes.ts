import type { FastifyPluginAsync } from 'fastify';
import type { AppContext } from '../app.js';
import { notImplemented } from '../lib/errors.js';

/**
 * 中继接口 /api/devices/{deviceId}/tv/*，见 docs/implementation.md 7.4。
 * 检查顺序：会话 → 归属 → 订阅 → 在线 → 转发（最多 10 秒）。
 */
export function relayRoutes(_ctx: AppContext): FastifyPluginAsync {
  return async (app) => {
    app.all<{ Params: { deviceId: string; '*': string } }>(
      '/api/devices/:deviceId/tv/*',
      async (_req, reply) => {
        // TODO(阶段 2): 依次检查后调用 ctx.hub.request(...)，原样返回电视的状态码和应答体
        return notImplemented(reply);
      },
    );
  };
}
