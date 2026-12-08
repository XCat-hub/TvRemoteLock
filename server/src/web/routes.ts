import type { FastifyPluginAsync } from 'fastify';
import type { AppContext } from '../app.js';
import { layout } from './layout.js';

// 网页，见 docs/implementation.md 7.3。服务端直接输出 HTML，不用前端框架。
export function webRoutes(_ctx: AppContext): FastifyPluginAsync {
  return async (app) => {
    const html = (title: string, body: string) => layout(title, body);

    app.get('/', async (_req, reply) =>
      reply.type('text/html').send(html('TvRemoteLock', '<h1>TvRemoteLock</h1><p>TODO: landing page</p>')),
    );
    app.get('/privacy', async (_req, reply) =>
      reply.type('text/html').send(html('Privacy Policy', '<h1>Privacy Policy</h1><p>TODO</p>')),
    );
    app.get('/terms', async (_req, reply) =>
      reply.type('text/html').send(html('Terms of Service', '<h1>Terms of Service</h1><p>TODO</p>')),
    );
    app.get('/login', async (_req, reply) =>
      reply.type('text/html').send(html('Sign in', '<h1>Sign in</h1><p>TODO</p>')),
    );
    app.post('/login', async (_req, reply) => reply.code(501).send('Not implemented'));

    // TODO(阶段 3): 核对一次性票据 / 网页会话；无会话跳 /login
    app.get('/subscribe', async (_req, reply) =>
      reply.type('text/html').send(html('Subscription', '<h1>Subscription</h1><p>TODO</p>')),
    );
    app.post('/subscribe/checkout', async (_req, reply) => reply.code(501).send('Not implemented'));
    app.post('/subscribe/manage', async (_req, reply) => reply.code(501).send('Not implemented'));
    app.get('/subscribe/done', async (_req, reply) =>
      reply
        .type('text/html')
        .send(html('Thank you', '<h1>Thank you</h1><p>You can now return to the app.</p>')),
    );
  };
}
