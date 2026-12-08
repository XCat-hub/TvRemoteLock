import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { isSubscriptionActive } from '../src/billing/subscription.js';

const DAY = 24 * 60 * 60 * 1000;

describe('isSubscriptionActive', () => {
  const end = Date.UTC(2026, 0, 31);

  it('active within period', () => {
    assert.equal(isSubscriptionActive('active', end, end - DAY), true);
  });

  it('allows 1 day grace after period end', () => {
    assert.equal(isSubscriptionActive('active', end, end + DAY - 1), true);
    assert.equal(isSubscriptionActive('active', end, end + DAY), false);
  });

  it('scheduled cancel still valid until period end', () => {
    assert.equal(isSubscriptionActive('scheduled_cancel', end, end - 1), true);
  });

  it('invalid statuses', () => {
    assert.equal(isSubscriptionActive('invalid', end, end - DAY), false);
    assert.equal(isSubscriptionActive(null, null), false);
  });
});
