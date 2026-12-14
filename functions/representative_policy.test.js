'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const p = require('./representative_policy');

test('Iraqi phone normalization supports Arabic digits and 07/+964/00964 formats', () => {
  assert.equal(p.normalizeIraqiPhone('07801234567'), '+9647801234567');
  assert.equal(p.normalizeIraqiPhone('٠٧٧٠١٢٣٤٥٦٧'), '+9647701234567');
  assert.equal(p.normalizeIraqiPhone('+96407901234567'), '+9647901234567');
  assert.equal(p.normalizeIraqiPhone('009647501234567'), '+9647501234567');
  assert.equal(p.normalizeIraqiPhone('12345'), null);
  assert.equal(p.normalizeIraqiPhone('abc07801234567'), null);
});

test('multi-factor duplicate detection blocks same activity but allows same owner with multiple distinct activities', () => {
  const existing = {
    activityName: 'شاليه النخيل الذهبي',
    activityType: 'chalet',
    phone: '07801112222',
    areaId: 'ramadi',
    address: 'الرمادي شارع 60',
    linkedOwnerUid: 'owner_multi',
  };

  // Exact same chalet by 2nd rep -> DUPLICATE
  const dup = p.evaluateDuplicateMatch({
    activityName: 'شاليه النخيل الذهبي',
    activityType: 'chalet',
    phone: '+9647801112222',
    areaId: 'ramadi',
    address: 'الرمادي شارع 60',
  }, existing);
  assert.equal(dup.isDuplicate, true);

  // Same owner + same phone + DIFFERENT chalet name -> ALLOWED
  const secondChalet = p.evaluateDuplicateMatch({
    activityName: 'شاليه الفرات الهادئ',
    activityType: 'chalet',
    phone: '07801112222',
    areaId: 'ramadi',
    address: 'الرمادي حي التأميم',
    linkedOwnerUid: 'owner_multi',
  }, existing);
  assert.equal(secondChalet.isDuplicate, false);

  // Same owner + same phone + farm (different activity type) -> ALLOWED
  const farm = p.evaluateDuplicateMatch({
    activityName: 'شاليه النخيل الذهبي',
    activityType: 'farm',
    phone: '07801112222',
    areaId: 'ramadi',
    address: 'الرمادي شارع 60',
    linkedOwnerUid: 'owner_multi',
  }, existing);
  assert.equal(farm.isDuplicate, false);
});

test('protection window enforces 48h unverified and 14d verified lifetimes', () => {
  const now = 1_700_000_000_000;
  const unverifiedLead = {
    leadStatus: 'new',
    attributionStatus: 'pending',
    createdAtMs: now - 24 * 3600000,
    protectionExpiresAt: now + 24 * 3600000,
  };
  assert.equal(p.isLeadProtectionActive(unverifiedLead, p.DEFAULT_SETTINGS, now), true);

  const expiredLead = {
    leadStatus: 'new',
    attributionStatus: 'pending',
    createdAtMs: now - 50 * 3600000,
    protectionExpiresAt: now - 2 * 3600000,
  };
  assert.equal(p.isLeadProtectionActive(expiredLead, p.DEFAULT_SETTINGS, now), false);

  const verifiedExpiry = p.computeProtectionExpiryMs(true, p.DEFAULT_SETTINGS, now);
  assert.equal(verifiedExpiry - now, 14 * 86400000);
});

test('commission tariff resolves all 4 activity types with version and rejects invalid transitions', () => {
  assert.equal(p.resolveCommissionAmount('office').commissionAmount, 5000);
  assert.equal(p.resolveCommissionAmount('chalet').commissionAmount, 7500);
  assert.equal(p.resolveCommissionAmount('farm').commissionAmount, 7500);
  assert.equal(p.resolveCommissionAmount('hall').commissionAmount, 10000);
  assert.equal(p.resolveCommissionAmount('hall').commissionRateVersion, 1);

  assert.equal(p.canTransitionCommission('Eligible', 'Approved'), true);
  assert.equal(p.canTransitionCommission('Approved', 'Paid'), true);
  assert.equal(p.canTransitionCommission('Paid', 'Rejected'), false);
  assert.equal(p.canTransitionCommission('Eligible', 'Paid'), false);
});

test('short unambiguous referral codes (R-7K9P2) and legacy codes (REP-99Q3ZR) both validate cleanly', () => {
  const policy = require('./representative_policy');
  assert.equal(policy.validateReferralCodeFormat('r-7k9p2'), 'R-7K9P2');
  assert.equal(policy.validateReferralCodeFormat('REP-99Q3ZR'), 'REP-99Q3ZR');
  assert.equal(policy.validateReferralCodeFormat('R-0O1IL'), null); // ambiguous chars rejected
  assert.equal(policy.validateReferralCodeFormat('INVALID'), null);
});

test('tariff versioning respects enabledTypes and scheduled future effectiveFromMs without altering past rates', () => {
  const policy = require('./representative_policy');
  const now = 1_750_000_000_000;
  const settings = {
    currency: 'IQD',
    rateVersion: 2,
    commissionRates: { office: 6000, chalet: 8000, farm: 8000, hall: 12000 },
    enabledTypes: { office: true, chalet: false, farm: true, hall: true },
    pendingTariff: {
      rateVersion: 3,
      commissionRates: { office: 7000, chalet: 9000, farm: 9000, hall: 15000 },
      enabledTypes: { office: true, chalet: true, farm: true, hall: true },
      effectiveFromMs: now + 86400000,
    },
  };

  // Before future effective date: uses v2, chalet disabled
  const officeNow = policy.resolveCommissionAmount('office', settings, now);
  assert.equal(officeNow.enabled, true);
  assert.equal(officeNow.commissionAmount, 6000);
  assert.equal(officeNow.commissionRateVersion, 2);

  const chaletNow = policy.resolveCommissionAmount('chalet', settings, now);
  assert.equal(chaletNow.enabled, false);
  assert.equal(chaletNow.commissionAmount, 0);

  // After future effective date: automatically activates v3
  const chaletLater = policy.resolveCommissionAmount('chalet', settings, now + 86400000 + 1000);
  assert.equal(chaletLater.enabled, true);
  assert.equal(chaletLater.commissionAmount, 9000);
  assert.equal(chaletLater.commissionRateVersion, 3);
});
