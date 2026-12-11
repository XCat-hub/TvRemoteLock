import Fastify, { type FastifyInstance } from 'fastify';
import cookie from '@fastify/cookie';
import formbody from '@fastify/formbody';
import type { Config } from './config.js';
import { cleanupExpiredRecords, openDb, type Db } from './db/index.js';
import { registerErrorHandler } from './lib/errors.js';
import { createRateLimiters, type RateLimiters } from './lib/rateLimit.js';
import { accountRoutes } from './account/routes.js';
import { deviceRoutes } from './devices/routes.js';
import { DeviceHub } from './relay/hub.js';
import { relayRoutes } from './relay/routes.js';
import { attachDeviceSocket } from './relay/socket.js';
import { CreemBilling, type FetchLike } from './billing/creem.js';
import { webhookRoutes } from './billing/webhook.js';
import { webRoutes } from './web/routes.js';

export interface AppContext {
  config: Config;
  db: Db;
  hub: DeviceHub;
  billing: CreemBilling;
  rateLimiters: RateLimiters;
}

export interface BuildAppOptions {
  logger?: boolean;
  fetchImpl?: FetchLike;
}

const CLEANUP_INTERVAL_MS = 15 * 60 * 1000;

declare module 'fastify' {
  interface FastifyInstance {
    ctx: AppContext;
  }
}

export async function buildApp(
  config: Config,
  options: BuildAppOptions = {},
): Promise<FastifyInstance> {
  const app = Fastify({
    logger: options.logger ?? true,
    trustProxy: config.trustProxy,
  });

  const ctx: AppContext = {
    config,
    db: openDb(config.databasePath),
    hub: new DeviceHub(),
    billing: new CreemBilling(config.creem, options.fetchImpl),
    rateLimiters: createRateLimiters(),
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

  const cleanupTimer = setInterval(() => {
    try {
      cleanupExpiredRecords(ctx.db);
    } catch (err) {
      app.log.error(err, 'Failed to clean up expired database records');
    }
  }, CLEANUP_INTERVAL_MS);
  cleanupTimer.unref();

  app.addHook('onClose', async () => {
    clearInterval(cleanupTimer);
    ctx.rateLimiters.destroy();
    ctx.db.close();
  });

  app.decorate('ctx', ctx);
  return app;
}
