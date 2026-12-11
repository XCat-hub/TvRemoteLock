export type SubscriptionStatus =
  | 'active'
  | 'trialing'
  | 'scheduled_cancel'
  | 'canceled'
  | 'expired'
  | 'unpaid'
  | 'paused'
  | 'refunded'
  | 'disputed'
  | 'invalid';

export const SUBSCRIPTION_GRACE_MS = 24 * 60 * 60 * 1000;

/**
 * A subscription is active if its status is active, trialing, or scheduled_cancel,
 * and the current time is earlier than currentPeriodEnd + 24 hours grace period.
 * Refunded, disputed, canceled, expired, unpaid, paused, or invalid statuses
 * are immediately inactive.
 *
 * See docs/implementation.md section 7.6.
 */
export function isSubscriptionActive(
  status: SubscriptionStatus | string | null | undefined,
  currentPeriodEndMs: number | null | undefined,
  nowMs = Date.now(),
): boolean {
  if (!status || currentPeriodEndMs === null || currentPeriodEndMs === undefined) {
    return false;
  }
  if (status !== 'active' && status !== 'trialing' && status !== 'scheduled_cancel') {
    return false;
  }
  return nowMs < currentPeriodEndMs + SUBSCRIPTION_GRACE_MS;
}

/**
 * Returns true if the subscription is scheduled to cancel at the end of the current period.
 */
export function isCancelScheduled(status: SubscriptionStatus | string | null | undefined): boolean {
  return status === 'scheduled_cancel';
}
