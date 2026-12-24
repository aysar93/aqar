'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  detectContactLeakage,
  sanitizeNotificationText,
  calculateProjectCommission,
  canUnitTransitionToReserved,
  canUnitTransitionToSold,
  sanitizeRequestForOwner,
  isValidAppointmentDate,
  isValidAppointmentTime,
  canAppointmentTransition,
  sanitizeAppointmentForOwner,
  baghdadDateTimeToUtcMs,
  computeAppointmentReminderWindow,
  isAppointmentReminderDue,
} = require('./residential_projects_policy');

test('G59/G60 Contact Leakage Guard detects Iraqi phones, obfuscated separators, Arabic-Indic digits, spelled phones, emails, WhatsApp, personal URLs, and filenames', () => {
  assert.equal(detectContactLeakage('مرحباً، أرغب بشراء شقة 120 متر بسعر 95 مليون').blocked, false);
  assert.equal(detectContactLeakage('تواصل معي على 07701234567').blocked, true);
  assert.equal(detectContactLeakage('رقمي ٠٧٨٠٩٨٧٦٥٤٣ واتساب').blocked, true);
  assert.equal(detectContactLeakage('راسلني على +964 771 222 3344').blocked, true);
  assert.equal(detectContactLeakage('اتصل على 0770*123*4567 أو 0770/123/4567').blocked, true);
  assert.equal(detectContactLeakage('رقمي صفر سبعة سبعة صفر').blocked, true);
  assert.equal(detectContactLeakage('البريد buyer@example.com').blocked, true);
  assert.equal(detectContactLeakage('https://wa.me/9647701112233').blocked, true);
  assert.equal(detectContactLeakage('موقعي الشخصي https://myrealestate.iq').blocked, true);
  assert.equal(detectContactLeakage('حسابي @my_insta_handle').blocked, true);
  assert.equal(detectContactLeakage('مرفق المخطط', 'plan_07701234567.pdf').blocked, true);
  assert.equal(sanitizeNotificationText('اتصل بـ 07701234567').includes('0770'), false);
});

test('G59/G60 Commission Calculation supports percentage, fixed, tiered, discounts, waivers, and rejects invalid inputs', () => {
  const pct = calculateProjectCommission(100000000, {
    commissionType: 'percentage',
    ratePercent: 2.5,
    discountAmount: 500000,
  });
  assert.equal(pct.grossAmount, 2500000);
  assert.equal(pct.netAmount, 2000000);

  const fixed = calculateProjectCommission(80000000, {
    commissionType: 'fixed',
    fixedAmount: 1500000,
  });
  assert.equal(fixed.netAmount, 1500000);

  // Tiered: first 100M @ 2% = 2M, next 50M @ 1% = 500k => 2.5M total
  const tiered = calculateProjectCommission(150000000, {
    commissionType: 'tiered',
    tiers: [
      { upTo: 100000000, ratePercent: 2 },
      { upTo: null, ratePercent: 1 },
    ],
  });
  assert.equal(tiered.grossAmount, 2500000);
  assert.equal(tiered.netAmount, 2500000);

  const waived = calculateProjectCommission(80000000, {
    commissionType: 'fixed',
    fixedAmount: 1500000,
    isWaived: true,
  });
  assert.equal(waived.netAmount, 0);
  assert.equal(waived.waived, true);

  assert.throws(() => calculateProjectCommission(0, { commissionType: 'fixed', fixedAmount: 1000 }), /invalid_agreed_price/);
  assert.throws(() => calculateProjectCommission(50000000, null), /missing_commission_agreement/);
  assert.throws(() => calculateProjectCommission(50000000, { commissionType: 'tiered', tiers: [] }), /invalid_commission_tiers/);
});

test('G59 Unit State Transitions & Owner PII Sanitization enforce strict isolation', () => {
  assert.equal(canUnitTransitionToReserved('available'), true);
  assert.equal(canUnitTransitionToReserved('reserved'), false);
  assert.equal(canUnitTransitionToReserved('sold'), false);
  assert.equal(canUnitTransitionToSold('reserved'), true);
  assert.equal(canUnitTransitionToSold('sold'), false);

  const sanitized = sanitizeRequestForOwner({
    requestId: 'r1',
    requestCode: 'RP-1234',
    customerAlias: 'عميل #1234',
    customerUid: 'cust_secret',
    customerName: 'أحمد علي',
    customerPhone: '07701234567',
    customerEmail: 'a@b.com',
    preferredContactTime: 'مساءً',
    internalNotes: 'ملاحظة سرية',
    paymentMethod: 'cash',
  });
  assert.equal(sanitized.customerUid, undefined);
  assert.equal(sanitized.customerName, undefined);
  assert.equal(sanitized.customerPhone, undefined);
  assert.equal(sanitized.customerEmail, undefined);
  assert.equal(sanitized.internalNotes, undefined);
  assert.equal(sanitized.customerAlias, 'عميل #1234');
});

test('G61 Appointment Policy validates dates/times, state transitions, and Owner PII sanitization', () => {
  assert.equal(isValidAppointmentDate('2026-12-28'), true);
  assert.equal(isValidAppointmentDate('2026-02-30'), false);
  assert.equal(isValidAppointmentDate('28-12-2026'), false);
  assert.equal(isValidAppointmentTime('14:30'), true);
  assert.equal(isValidAppointmentTime('25:00'), false);

  assert.equal(canAppointmentTransition('pending_review', 'confirmed'), true);
  assert.equal(canAppointmentTransition('pending_review', 'customer_confirmation_pending'), true);
  assert.equal(canAppointmentTransition('customer_confirmation_pending', 'rescheduled'), true);
  assert.equal(canAppointmentTransition('confirmed', 'completed'), true);
  assert.equal(canAppointmentTransition('completed', 'confirmed'), false);
  assert.equal(canAppointmentTransition('rejected', 'confirmed'), false);

  const sanitizedAppt = sanitizeAppointmentForOwner({
    appointmentId: 'a1',
    referenceCode: 'APT-99',
    customerUid: 'cust_1',
    customerName: 'سعد',
    customerPhone: '07701234567',
    customerNotes: 'ملاحظة خاصة',
    adminNotes: 'ملاحظة إدارية',
    requestedDate: '2026-12-28',
    requestedTime: '10:00',
  });
  assert.equal(sanitizedAppt.customerUid, undefined);
  assert.equal(sanitizedAppt.customerName, undefined);
  assert.equal(sanitizedAppt.customerPhone, undefined);
  assert.equal(sanitizedAppt.customerNotes, undefined);
  assert.equal(sanitizedAppt.adminNotes, undefined);
  assert.equal(sanitizedAppt.referenceCode, 'APT-99');
});

test('G62 Asia/Baghdad UTC+3 Timezone Conversion & Reminder Window Logic', () => {
  // 2026-12-28 10:00 Asia/Baghdad MUST equal 2026-12-28 07:00 UTC exactly
  const utcMs = baghdadDateTimeToUtcMs('2026-12-28', '10:00');
  assert.equal(utcMs, Date.UTC(2026, 11, 28, 7, 0, 0, 0));

  const win = computeAppointmentReminderWindow('2026-12-28', '10:00', 120);
  assert.equal(win.reminderDueAtMs, Date.UTC(2026, 11, 28, 5, 0, 0, 0));

  const baseAppt = {
    status: 'confirmed',
    reminderStatus: 'pending',
    confirmedDate: '2026-12-28',
    confirmedTime: '10:00',
    appointmentAtMs: utcMs,
  };
  // 04:59 UTC (07:59 Baghdad) -> not yet due (121 min before)
  assert.equal(isAppointmentReminderDue(baseAppt, Date.UTC(2026, 11, 28, 4, 59, 0, 0), 120), false);
  // 05:30 UTC (08:30 Baghdad) -> due (90 min before)
  assert.equal(isAppointmentReminderDue(baseAppt, Date.UTC(2026, 11, 28, 5, 30, 0, 0), 120), true);
  // 07:05 UTC (10:05 Baghdad) -> already past -> false
  assert.equal(isAppointmentReminderDue(baseAppt, Date.UTC(2026, 11, 28, 7, 5, 0, 0), 120), false);
  // Cancelled / completed / pending_review -> NEVER due
  assert.equal(isAppointmentReminderDue({ ...baseAppt, status: 'cancelled_by_customer' }, Date.UTC(2026, 11, 28, 5, 30, 0, 0), 120), false);
  assert.equal(isAppointmentReminderDue({ ...baseAppt, status: 'completed' }, Date.UTC(2026, 11, 28, 5, 30, 0, 0), 120), false);
  assert.equal(isAppointmentReminderDue({ ...baseAppt, status: 'pending_review' }, Date.UTC(2026, 11, 28, 5, 30, 0, 0), 120), false);
});
