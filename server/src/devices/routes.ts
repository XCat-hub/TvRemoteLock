import type { FastifyPluginAsync } from 'fastify';
import type { AppContext } from '../app.js';
import { notImplemented } from '../lib/errors.js';

// 设备相关接口，见 docs/implementation.md 7.3、7.5
export function deviceRoutes(_ctx: AppContext): FastifyPluginAsync {
  return async (app) => {
    // 给电视
    app.post('/api/device/register', async (_req, reply) => notImplemented(reply));

    // 给客户端
    app.get('/api/devices', async (_req, reply) => notImplemented(reply));
    app.post('/api/devices/bind', async (_req, reply) => notImplemented(reply));
    app.delete<{ Params: { deviceId: string } }>('/api/devices/:deviceId', async (_req, reply) =>
      notImplemented(reply),
    );
  };
}
