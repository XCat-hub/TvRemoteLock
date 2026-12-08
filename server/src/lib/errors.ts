import type { FastifyInstance, FastifyReply } from 'fastify';

// 错误码，见 docs/implementation.md 4.6
export type ErrorCode =
  | 'unauthorized'
  | 'pin_locked'
  | 'invalid_argument'
  | 'subscription_required'
  | 'device_offline'
  | 'timeout'
  | 'not_found'
  | 'not_implemented'
  | 'internal';

export class ApiError extends Error {
  constructor(
    public readonly status: number,
    public readonly code: ErrorCode,
    message: string = code,
    public readonly extra?: Record<string, unknown>,
  ) {
    super(message);
  }
}

export function notImplemented(reply: FastifyReply): FastifyReply {
  return reply.code(501).send({ error: 'not_implemented', message: 'Not implemented yet' });
}

export function registerErrorHandler(app: FastifyInstance): void {
  app.setErrorHandler((err, _req, reply) => {
    if (err instanceof ApiError) {
      return reply.code(err.status).send({ error: err.code, message: err.message, ...err.extra });
    }
    app.log.error(err);
    return reply.code(500).send({ error: 'internal', message: 'Internal error' });
  });
}
