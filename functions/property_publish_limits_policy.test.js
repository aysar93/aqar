'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  getBaghdadDayKey,
  getNextBaghdadMidnightMs,
  normalizeLimitValue,
  isOfficeAccountExempt,
  resolveEffectivePublishPolicy,
  evaluatePublishAttempt,
} = require('./property_publish_limits_policy');

test('Asia/Baghdad day key rolls over strictly at UTC+3 midnight', () => {
  // 2026-12-23T20:59:59Z == 2026-12-23T23:59:59+03:00
  const justBeforeMidnight = Date.parse('2026-12-23T20:59:59.000Z');
  // 2026-12-23T21:00:00Z == 2026-12-24T00:00:00+03:00
  const exactMidnight = Date.parse('2026-12-23T21:00:00.000Z');

  assert.equal(getBaghdadDayKey(justBeforeMidnight), '2026-12-23');
  assert.equal(getBaghdadDayKey(exactMidnight), '2026-12-24');
  assert.equal(getNextBaghdadMidnightMs(justBeforeMidnight), exactMidnight);
  assert.equal(getNextBaghdadMidnightMs(exactMidnight), Date.parse('2026-12-24T21:00:00.000Z'));
});

test('Regular user daily limit (1/day) blocks 2nd publish and allows next Baghdad day', () => {
  const policy = resolveEffectivePublishPolicy({
    isOfficeExempt: false,
    globalPolicy: { enabled: true, dailyLimit: 1, activeLimit: null },
  });
  const first = evaluatePublishAttempt({ policy, dailyUsedCount: 0 });
  assert.equal(first.allowed, true);
  assert.equal(first.dailyRemaining, 0);

  const second = evaluatePublishAttempt({ policy, dailyUsedCount: 1 });
  assert.equal(second.allowed, false);
  assert.equal(second.reason, 'daily_limit_reached');
  assert.equal(second.code, 'resource-exhausted');
  assert.match(second.messageAr, /وصلت إلى الحد المسموح لنشر العقارات اليوم/);
});

test('Custom per-user limit overrides global policy & unlimited override bypasses global cap', () => {
  const higher = resolveEffectivePublishPolicy({
    isOfficeExempt: false,
    globalPolicy: { enabled: true, dailyLimit: 1 },
    userOverride: { enabled: true, unlimited: false, dailyLimit: 5 },
  });
  assert.equal(higher.source, 'user_custom');
  assert.equal(higher.dailyLimit, 5);
  assert.equal(evaluatePublishAttempt({ policy: higher, dailyUsedCount: 4 }).allowed, true);
  assert.equal(evaluatePublishAttempt({ policy: higher, dailyUsedCount: 5 }).allowed, false);

  const unlimited = resolveEffectivePublishPolicy({
    isOfficeExempt: false,
    globalPolicy: { enabled: true, dailyLimit: 1 },
    userOverride: { enabled: true, unlimited: true },
  });
  assert.equal(unlimited.dailyLimit, null);
  assert.equal(evaluatePublishAttempt({ policy: unlimited, dailyUsedCount: 999 }).allowed, true);
});

test('Office accounts are strictly exempt server-side; spoofed client flags fail', () => {
  assert.equal(
    isOfficeAccountExempt({
      userData: { uid: 'u_owner' },
      officeData: { status: 'active', ownerId: 'u_owner' },
      activeOfficeId: 'off_1',
    }),
    true,
  );
  // Spoofed/foreign office ownership MUST NOT be exempt
  assert.equal(
    isOfficeAccountExempt({
      userData: { uid: 'u_attacker' },
      officeData: { status: 'active', ownerId: 'u_owner' },
      activeOfficeId: 'off_1',
    }),
    false,
  );
  // Inactive office MUST NOT be exempt
  assert.equal(
    isOfficeAccountExempt({
      userData: { uid: 'u_owner' },
      officeData: { status: 'suspended', ownerId: 'u_owner' },
      activeOfficeId: 'off_1',
    }),
    false,
  );
  const exemptPolicy = resolveEffectivePublishPolicy({
    isOfficeExempt: true,
    globalPolicy: { enabled: true, dailyLimit: 1, activeLimit: 1 },
  });
  assert.equal(exemptPolicy.source, 'office_exempt');
  assert.equal(evaluatePublishAttempt({ policy: exemptPolicy, dailyUsedCount: 50, activePropertyCount: 50 }).allowed, true);
});

test('Edits, idempotent replays, and active vs daily separation work correctly', () => {
  const policy = resolveEffectivePublishPolicy({
    isOfficeExempt: false,
    globalPolicy: { enabled: true, dailyLimit: 3, activeLimit: 2 },
  });
  assert.equal(evaluatePublishAttempt({ policy, dailyUsedCount: 3, isEdit: true }).allowed, true);
  assert.equal(evaluatePublishAttempt({ policy, dailyUsedCount: 3, isDuplicateIdempotency: true }).allowed, true);
  const activeBlocked = evaluatePublishAttempt({ policy, dailyUsedCount: 0, activePropertyCount: 2 });
  assert.equal(activeBlocked.allowed, false);
  assert.equal(activeBlocked.reason, 'active_limit_reached');
  assert.throws(() => normalizeLimitValue(0, { allowNull: false }));
  assert.throws(() => normalizeLimitValue(-2));
});
