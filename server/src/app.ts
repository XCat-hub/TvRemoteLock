import Fastify, { type FastifyInstance } from 'fastify';
import cookie from '@fastify/cookie';
import formbody from '@fastify/formbody';
import type { Config } from './config.js';
import { openDb } from './db/index.js';
import { registerErrorHandler } from './lib/errors.js';
import { accountRoutes } from './account/routes.js';
import { deviceRoutes } from './devices/routes.js';
import { DeviceHub } from './relay/hub.js';
import { relayRoutes } from './relay/routes.js';
import { attachDeviceSocket } from './relay/socket.js';
import { CreemBilling } from './billing/creem.js';
import { webhookRoutes } from './billing/webhook.js';
import { webRoutes } from './web/routes.js';

export interface AppContext {
  config: Config;
  db: ReturnType<typeof openDb>;
  hub: DeviceHub;
  billing: CreemBilling;
}

export async function buildApp(config: Config): Promise<FastifyInstance> {
  const app = Fastify({ logger: true });

  const ctx: AppContext = {
    config,
    db: openDb(config.dbPath),
    hub: new DeviceHub(),
    billing: new CreemBilling(config.creem),
  };

  await app.register(cookie);
  await app.register(formbody);
  registerErrorHandler(app);

  await app.register(accountRoutes(ctx));
  await app.register(deviceRoutes(ctx));
  await app.register(relayRoutes(ctx));
  await app.register(webhookRoutes(ctx));
  await app.register(webRoutes(ctx));

  attachDeviceSocket(app, ctx);

  app.addHook('onClose', async () => {
    ctx.db.close();
  });

  return app;
}
