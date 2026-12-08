import type { FastifyPluginAsync } from 'fastify';
import type { AppContext } from '../app.js';
import { notImplemented } from '../lib/errors.js';

// 给客户端的账号接口，见 docs/implementation.md 7.3、7.7
export function accountRoutes(_ctx: AppContext): FastifyPluginAsync {
  return async (app) => {
    app.post('/api/account/register', async (_req, reply) => notImplemented(reply));
    app.post('/api/account/login', async (_req, reply) => notImplemented(reply));
    app.post('/api/account/logout', async (_req, reply) => notImplemented(reply));
    app.get('/api/account/me', async (_req, reply) => notImplemented(reply));
    app.delete('/api/account', async (_req, reply) => notImplemented(reply));
    app.post('/api/account/web-ticket', async (_req, reply) => notImplemented(reply));
  };
}
