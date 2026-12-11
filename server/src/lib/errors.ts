import type { FastifyInstance } from 'fastify';

// Error codes, see protocol/tv-api.md and protocol/server-api.md
export type ErrorCode =
  | 'unauthorized'
  | 'pin_locked'
  | 'invalid_argument'
  | 'subscription_required'
  | 'device_offline'
  | 'timeout'
  | 'not_found'
  | 'email_exists'
  | 'active_subscription'
  | 'device_exists'
  | 'invalid_bind_code'
  | 'already_bound'
  | 'rate_limited'
  | 'bad_gateway'
  | 'internal';

export class ApiError extends Error {
  constructor(
    public readonly status: number,
    public readonly code: ErrorCode,
    message: string = code,
    public readonly extra?: Record<string, unknown>,
  ) {
    super(message);
    this.name = 'ApiError';
  }
}

export function registerErrorHandler(app: FastifyInstance): void {
  app.setErrorHandler((err, _req, reply) => {
    if (err instanceof ApiError) {
      return reply.code(err.status).send({
        error: err.code,
        message: err.message,
        ...err.extra,
      });
    }

    const fastifyErr = err as { statusCode?: number; message?: string };
    if (fastifyErr && fastifyErr.statusCode === 400) {
      return reply.code(400).send({
        error: 'invalid_argument',
        message: fastifyErr.message || 'Invalid request',
      });
    }

    app.log.error(err);
    return reply.code(500).send({
      error: 'internal',
      message: 'Internal error',
    });
  });

  app.setNotFoundHandler((req, reply) => {
    if (req.url.startsWith('/api/')) {
      return reply.code(404).send({
        error: 'not_found',
        message: 'Not found',
      });
    }
    return reply
      .code(404)
      .type('text/html; charset=utf-8')
      .send(
        '<!doctype html><html lang="en"><head><meta charset="utf-8"><title>404 Not Found</title></head>' +
          '<body style="font-family:system-ui,sans-serif;max-width:600px;margin:4rem auto;padding:0 1rem;">' +
          '<h1>404 — Page Not Found</h1><p>The page you requested does not exist.</p>' +
          '<p><a href="/">Back to Home</a></p></body></html>',
      );
  });
}
