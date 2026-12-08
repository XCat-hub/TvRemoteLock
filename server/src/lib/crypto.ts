import crypto from 'node:crypto';

/** 生成随机令牌（会话、票据、设备密钥）。 */
export function randomToken(bytes = 32): string {
  return crypto.randomBytes(bytes).toString('base64url');
}

/** 令牌只存哈希。 */
export function hashToken(token: string): string {
  return crypto.createHash('sha256').update(token).digest('hex');
}

/** 6 位数字绑定码。 */
export function randomBindCode(): string {
  return crypto.randomInt(0, 1_000_000).toString().padStart(6, '0');
}

// TODO(阶段 2): 密码加盐哈希（scrypt），见 8.1
export async function hashPassword(_password: string): Promise<string> {
  throw new Error('not implemented');
}

export async function verifyPassword(_password: string, _hash: string): Promise<boolean> {
  throw new Error('not implemented');
}
