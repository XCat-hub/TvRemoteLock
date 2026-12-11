import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import {
  isCancelScheduled,
  isSubscriptionActive,
  SUBSCRIPTION_GRACE_MS,
} from '../src/billing/subscription.js';

const DAY = SUBSCRIPTION_GRACE_MS;

describe('subscription validity', () => {
  const end = Date.UTC(2026, 5, 30, 12, 0, 0);

  it('treats active and trialing as valid within period', () => {
    assert.equal(isSubscriptionActive('active', end, end - DAY), true);
    assert.equal(isSubscriptionActive('trialing', end, end - DAY), true);
    assert.equal(isCancelScheduled('active'), false);
    assert.equal(isCancelScheduled('trialing'), false);
  });

  it('allows exactly 24h grace period after currentPeriodEnd', () => {
    assert.equal(isSubscriptionActive('active', end, end), true);
    assert.equal(isSubscriptionActive('active', end, end + DAY - 1), true);
    assert.equal(isSubscriptionActive('active', end, end + DAY), false);
    assert.equal(isSubscriptionActive('active', end, end + DAY + 60_000), false);
  });

  it('keeps scheduled_cancel valid through end of period + grace and marks cancelScheduled', () => {
    assert.equal(isCancelScheduled('scheduled_cancel'), true);
    assert.equal(isSubscriptionActive('scheduled_cancel', end, end - 1), true);
    assert.equal(isSubscriptionActive('scheduled_cancel', end, end + DAY - 1), true);
    assert.equal(isSubscriptionActive('scheduled_cancel', end, end + DAY), false);
  });

  it('immediately invalidates refunded, disputed, canceled, expired, unpaid, paused, and invalid statuses', () => {
    const inactiveStatuses = [
      'refunded',
      'disputed',
      'canceled',
      'expired',
      'unpaid',
      'paused',
      'invalid',
    ] as const;

    for (const status of inactiveStatuses) {
      assert.equal(
        isSubscriptionActive(status, end, end - DAY),
        false,
        `expected ${status} to be inactive`,
      );
      assert.equal(isCancelScheduled(status), false);
    }
  });

  it('returns false when status or period end is null/undefined', () => {
    assert.equal(isSubscriptionActive(null, end, end - DAY), false);
    assert.equal(isSubscriptionActive('active', null, end - DAY), false);
    assert.equal(isSubscriptionActive(null, null), false);
    assert.equal(isCancelScheduled(null), false);
  });
});
