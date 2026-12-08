import type { FastifyRequest } from 'fastify';
import type { Db } from '../db/index.js';

export interface SessionUser {
  userId: number;
  email: string;
}

/**
 * 从 Authorization: Bearer 头（客户端）或 Cookie（网页）解析会话。
 * 会话 30 天有效，见 docs/implementation.md 7.2。
 */
export function resolveSession(_db: Db, _req: FastifyRequest): SessionUser | null {
  // TODO(阶段 2)
  return null;
}
