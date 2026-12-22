'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  normalizeIraqiPhone,
  normalizeEmail,
  sha256Hex,
  hmacSha256Hex,
  timingSafeHashEquals,
  resolveIdentityHmacSecret,
  evaluateAccountRestriction,
  isBlockedIdentitySnapActive,
} = require('./identity_policy');

const TEST_SECRET = 'unit-test-hmac-secret-key-minimum-32-chars';

test('identity_policy normalizes Iraqi phone & email formats consistently', () => {
  const expected = '+9647801234567';
  for (const variant of [
    '+9647801234567',
    '07801234567',
    '009647801234567',
    '9647801234567',
    '7801234567',
    '0780-123-4567',
    '٠٧٨٠١٢٣٤٥٦٧',
    '۰۷۸۰۱۲۳۴۵۶۷',
  ]) {
    assert.equal(normalizeIraqiPhone(variant), expected, `Failed for ${variant}`);
  }
  assert.equal(normalizeIraqiPhone('12345'), null);
  assert.equal(normalizeEmail('  User.Name@AQAR.Test  '), 'user.name@aqar.test');
});

test('resolveIdentityHmacSecret fails closed when missing, empty, or too short', () => {
  const prev = process.env.IDENTITY_HASH_HMAC_KEY;
  try {
    delete process.env.IDENTITY_HASH_HMAC_KEY;
    assert.throws(() => resolveIdentityHmacSecret(undefined), (e) => e.code === 'failed-precondition');
    assert.throws(() => resolveIdentityHmacSecret(''), (e) => e.code === 'failed-precondition');
    assert.throws(() => resolveIdentityHmacSecret('short-key'), (e) => e.code === 'failed-precondition');
    assert.equal(resolveIdentityHmacSecret(TEST_SECRET), TEST_SECRET);
  } finally {
    if (prev === undefined) delete process.env.IDENTITY_HASH_HMAC_KEY;
    else process.env.IDENTITY_HASH_HMAC_KEY = prev;
  }
});

test('timingSafeHashEquals performs safe fixed-length digest comparison', () => {
  const a = hmacSha256Hex('+9647801234567', TEST_SECRET);
  const b = hmacSha256Hex('+9647801234567', TEST_SECRET);
  const c = hmacSha256Hex('+9647801234568', TEST_SECRET);
  assert.equal(timingSafeHashEquals(a, b), true);
  assert.equal(timingSafeHashEquals(a.toUpperCase(), b), true);
  assert.equal(timingSafeHashEquals(a, c), false);
  assert.equal(timingSafeHashEquals('abcd', a), false);
  assert.equal(timingSafeHashEquals('not-hex', 'not-hex'), false);
});

test('evaluateAccountRestriction distinguishes permanent, temporary active, and expired bans cleanly', () => {
  const now = 1_700_000_000_000;

  // Permanent flags
  assert.deepEqual(evaluateAccountRestriction({ isBlocked: true }, null, now).isPermanent, true);
  assert.deepEqual(evaluateAccountRestriction({ disabled: true }, null, now).isPermanent, true);
  assert.deepEqual(evaluateAccountRestriction({}, { disabled: true }, now).isPermanent, true);
  assert.deepEqual(evaluateAccountRestriction({ moderationStatus: 'suspended' }, null, now).isPermanent, true);
  assert.deepEqual(evaluateAccountRestriction({ status: 'under_review' }, null, now).isPermanent, true);

  // Active temporary bans (ms & Timestamp-like)
  const tempMs = evaluateAccountRestriction({ isBlocked: true, blockedUntilMs: now + 60000 }, null, now);
  assert.equal(tempMs.restricted, true);
  assert.equal(tempMs.isPermanent, false);
  assert.equal(tempMs.expiresAtMs, now + 60000);

  const tempTs = evaluateAccountRestriction(
    { blockedUntil: { toMillis: () => now + 120000 } },
    null,
    now,
  );
  assert.equal(tempTs.restricted, true);
  assert.equal(tempTs.isPermanent, false);
  assert.equal(tempTs.expiresAtMs, now + 120000);

  // Expired temporary ban -> NOT restricted!
  const expired = evaluateAccountRestriction(
    { isBlocked: false, blockedUntilMs: now - 1000 },
    null,
    now,
  );
  assert.equal(expired.restricted, false);
  assert.equal(expired.expiresAtMs, null);
});

test('isBlockedIdentitySnapActive enforces expiry while keeping legacy docs without expiresAtMs active', () => {
  const now = 1_700_000_000_000;
  assert.equal(isBlockedIdentitySnapActive({ exists: false }, now), false);
  // Legacy G47 SHA-256 doc without expiresAtMs remains active
  assert.equal(
    isBlockedIdentitySnapActive({ exists: true, data: () => ({ kind: 'phone', reason: 'deleted_while_restricted' }) }, now),
    true,
  );
  // Permanent HMAC doc remains active
  assert.equal(
    isBlockedIdentitySnapActive({ exists: true, data: () => ({ isPermanent: true, expiresAtMs: null }) }, now),
    true,
  );
  // Active temporary HMAC doc blocks until expiry
  assert.equal(
    isBlockedIdentitySnapActive({ exists: true, data: () => ({ isPermanent: false, expiresAtMs: now + 5000 }) }, now),
    true,
  );
  // Expired temporary HMAC doc no longer blocks (audit doc remains intact)
  assert.equal(
    isBlockedIdentitySnapActive({ exists: true, data: () => ({ isPermanent: false, expiresAtMs: now - 1 }) }, now),
    false,
  );
});
