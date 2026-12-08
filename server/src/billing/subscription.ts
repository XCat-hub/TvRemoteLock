export type SubscriptionStatus =
  | 'active'
  | 'trialing'
  | 'scheduled_cancel'
  | 'canceled'
  | 'expired'
  | 'unpaid'
  | 'paused'
  | 'invalid';

const GRACE_MS = 24 * 60 * 60 * 1000;

/**
 * 订阅有效的定义，见 docs/implementation.md 7.6：
 * 状态为生效中、试用中或已预约取消，并且当前时间早于“当前周期结束时间加 1 天”。
 */
export function isSubscriptionActive(
  status: SubscriptionStatus | null,
  currentPeriodEndMs: number | null,
  nowMs = Date.now(),
): boolean {
  if (status === null || currentPeriodEndMs === null) return false;
  if (status !== 'active' && status !== 'trialing' && status !== 'scheduled_cancel') return false;
  return nowMs < currentPeriodEndMs + GRACE_MS;
}
