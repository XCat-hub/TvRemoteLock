/**
 * 简单的进程内固定窗口限流，见 docs/implementation.md 7.8。
 * 第一版单实例部署，不需要外部存储。
 */
export class RateLimiter {
  private readonly hits = new Map<string, { count: number; resetAt: number }>();

  constructor(
    private readonly limit: number,
    private readonly windowMs: number,
  ) {}

  /** 返回 true 表示允许。 */
  take(key: string, now = Date.now()): boolean {
    const entry = this.hits.get(key);
    if (!entry || entry.resetAt <= now) {
      this.hits.set(key, { count: 1, resetAt: now + this.windowMs });
      return true;
    }
    if (entry.count >= this.limit) return false;
    entry.count += 1;
    return true;
  }
}

export const limits = {
  login: () => new RateLimiter(5, 60_000),
  bindAttempt: () => new RateLimiter(10, 3_600_000),
  deviceRegister: () => new RateLimiter(10, 3_600_000),
  relay: () => new RateLimiter(60, 60_000),
};
