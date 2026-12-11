/**
 * In-memory fixed-window rate limiter with periodic expired-key cleanup.
 * See docs/implementation.md section 7.8.
 */
export class RateLimiter {
  private readonly hits = new Map<string, { count: number; resetAt: number }>();
  private readonly sweepTimer: NodeJS.Timeout;

  constructor(
    private readonly limit: number,
    private readonly windowMs: number,
    sweepIntervalMs = Math.max(windowMs, 60_000),
  ) {
    this.sweepTimer = setInterval(() => this.sweep(), sweepIntervalMs);
    this.sweepTimer.unref();
  }

  /** Returns true if allowed, false if rate limit exceeded. */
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

  /** Remove expired entries to prevent unbounded memory growth. */
  sweep(now = Date.now()): number {
    let removed = 0;
    for (const [key, entry] of this.hits) {
      if (entry.resetAt <= now) {
        this.hits.delete(key);
        removed += 1;
      }
    }
    return removed;
  }

  reset(): void {
    this.hits.clear();
  }

  destroy(): void {
    clearInterval(this.sweepTimer);
    this.hits.clear();
  }
}

export interface RateLimiters {
  auth: RateLimiter;
  bindAttempt: RateLimiter;
  deviceRegister: RateLimiter;
  relay: RateLimiter;
  destroy(): void;
}

export function createRateLimiters(): RateLimiters {
  const auth = new RateLimiter(5, 60_000);
  const bindAttempt = new RateLimiter(10, 3_600_000);
  const deviceRegister = new RateLimiter(10, 3_600_000);
  const relay = new RateLimiter(60, 60_000);

  return {
    auth,
    bindAttempt,
    deviceRegister,
    relay,
    destroy() {
      auth.destroy();
      bindAttempt.destroy();
      deviceRegister.destroy();
      relay.destroy();
    },
  };
}
