const test = require('node:test');
const assert = require('node:assert/strict');
const { getFirestore } = require('firebase-admin/firestore');

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  throw new Error('FIRESTORE_EMULATOR_HOST must be set (run under firebase emulators:exec)');
}

const fnIndex = require('./index');
const db = getFirestore();
const RUN_ID = `g48_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`;

function callReq(uid, data) {
  return { auth: { uid }, data };
}

// Compute Baghdad UTC+3 shift timestamps on a specific future UTC date (year, month 1-12, day)
function baghdadSlot(year, month, day, startMinute, endMinute, endDayOffset = 0) {
  const baseUtc = Date.UTC(year, month - 1, day, 0, 0, 0, 0) - 180 * 60000;
  const start = baseUtc + startMinute * 60000;
  const end = baseUtc + (endMinute + endDayOffset * 1440) * 60000;
  return { start, end };
}

// Find next future date matching target UTC day-of-week (0=Sun..5=Fri..6=Sat) at least minDaysAhead out
function futureDateForDay(targetDow, minDaysAhead = 14) {
  const d = new Date(Date.now() + minDaysAhead * 86400000);
  while (d.getUTCDay() !== targetDow) {
    d.setUTCDate(d.getUTCDate() + 1);
  }
  return { year: d.getUTCFullYear(), month: d.getUTCMonth() + 1, day: d.getUTCDate() };
}

async function seedUser(uid, extra = {}) {
  await db.doc(`users/${uid}`).set({
    uid,
    name: extra.name || `User ${uid}`,
    phone: extra.phone || '+9647801112233',
    isBlocked: false,
    isAdmin: Boolean(extra.isAdmin),
    canReviewBookingPayments: Boolean(extra.canReviewBookingPayments),
    ...extra,
  });
}

test('G48-B: Dynamic Admin Deposit Control (A -> B across categories, historical preservation, missing policy fail-closed, anti-tamper)', async () => {
  const adminUid = `${RUN_ID}_admin`;
  const ownerUid = `${RUN_ID}_owner`;
  const cust1Uid = `${RUN_ID}_cust1`;
  const cust2Uid = `${RUN_ID}_cust2`;
  await Promise.all([
    seedUser(adminUid, { isAdmin: true, name: 'إدارة الاختبار' }),
    seedUser(ownerUid, { name: 'مالك مزرعة' }),
    seedUser(cust1Uid, { name: 'عميل أول' }),
    seedUser(cust2Uid, { name: 'عميل ثاني' }),
  ]);

  // 1. Missing deposit policy must fail closed (never silently hardcode 50,000)
  await db.doc('settings/booking_categories_public').delete().catch(() => null);
  await db.doc('settings/booking_categories').delete().catch(() => null);
  await db.doc('settings/payment_configuration').delete().catch(() => null);

  await assert.rejects(
    () =>
      fnIndex.saveBookingVenue.run(
        callReq(ownerUid, {
          ownerId: ownerUid,
          name: 'مزرعة بلا سياسة',
          location: 'الرمادي',
          category: 'farm',
          pricingMode: 'fixed',
          price: 200000,
          cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
          terms: 'شروط الاختبار',
          active: false,
        }),
      ),
    /ضبط قيمة العربون/,
  );

  // 2. Admin sets dynamic category deposits (Value A) across all 4 categories
  await db.doc('settings/booking_categories_public').set({
    farm: { name: 'مزرعة', deposit: 42000 },
    chalet: { name: 'شاليه', deposit: 55000 },
    hall: { name: 'قاعة', deposit: 110000 },
    other: { name: 'أخرى', deposit: 30000 },
  });

  // Owner creates venues for farm, chalet, hall, other -> all inherit Admin category deposit dynamically
  const createdVenues = {};
  for (const [cat, expectedDep] of [
    ['farm', 42000],
    ['chalet', 55000],
    ['hall', 110000],
    ['other', 30000],
  ]) {
    const saved = await fnIndex.saveBookingVenue.run(
      callReq(ownerUid, {
        ownerId: ownerUid,
        name: `منشأة ${cat} ${RUN_ID}`,
        location: 'الفلوجة',
        category: cat,
        pricingMode: 'fixed',
        price: 300000,
        cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
        terms: 'شروط قياسية',
        active: false,
      }),
    );
    const vDoc = (await db.doc(`booking_venues/${saved.id}`).get()).data();
    assert.equal(vDoc.deposit, expectedDep, `${cat} venue must inherit Admin category deposit`);
    assert.equal(vDoc.depositOverride, false);
    assert.equal(vDoc.depositSource, 'category');
    await db.doc(`booking_venues/${saved.id}`).update({ active: true, verificationStatus: 'verified' });
    createdVenues[cat] = saved.id;
  }

  // 3. Customer 1 books Farm under Policy A (42,000); tampered deposit (10,000) is rejected
  const mon = futureDateForDay(1, 20);
  const slot1 = baghdadSlot(mon.year, mon.month, mon.day, 14 * 60, 12 * 60, 1);

  await assert.rejects(
    () =>
      fnIndex.requestBooking.run(
        callReq(cust1Uid, {
          requestId: `${RUN_ID}_tamper`,
          venueId: createdVenues.farm,
          start: slot1.start,
          end: slot1.end,
          price: 300000,
          deposit: 10000, // tampered!
          acceptedTerms: 'شروط قياسية',
          cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
          customerName: 'عميل أول',
          customerPhone: '07801112233',
          guestCount: 4,
        }),
      ),
    /راجع الأسعار والشروط/,
  );

  const b1 = await fnIndex.requestBooking.run(
    callReq(cust1Uid, {
      requestId: `${RUN_ID}_farm_a`,
      venueId: createdVenues.farm,
      start: slot1.start,
      end: slot1.end,
      price: 300000,
      deposit: 42000,
      acceptedTerms: 'شروط قياسية',
      cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
      customerName: 'عميل أول',
      customerPhone: '07801112233',
      guestCount: 4,
    }),
  );
  const b1DataBefore = (await db.doc(`bookings/${b1.id}`).get()).data();
  assert.equal(b1DataBefore.deposit, 42000);

  // 4. Admin updates Farm deposit from A (42,000) to B (67,000)
  await db.doc('settings/booking_categories_public').set(
    { farm: { name: 'مزرعة', deposit: 67000 } },
    { merge: true },
  );

  // Customer 2 books SAME Farm on next week -> old deposit A (42,000) is rejected, new deposit B (67,000) succeeds!
  const mon2 = futureDateForDay(1, 27);
  const slot2 = baghdadSlot(mon2.year, mon2.month, mon2.day, 14 * 60, 12 * 60, 1);

  await assert.rejects(
    () =>
      fnIndex.requestBooking.run(
        callReq(cust2Uid, {
          requestId: `${RUN_ID}_farm_stale`,
          venueId: createdVenues.farm,
          start: slot2.start,
          end: slot2.end,
          price: 300000,
          deposit: 42000, // stale A
          acceptedTerms: 'شروط قياسية',
          cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
          customerName: 'عميل ثاني',
          customerPhone: '07802223344',
          guestCount: 5,
        }),
      ),
    /راجع الأسعار والشروط/,
  );

  const b2 = await fnIndex.requestBooking.run(
    callReq(cust2Uid, {
      requestId: `${RUN_ID}_farm_b`,
      venueId: createdVenues.farm,
      start: slot2.start,
      end: slot2.end,
      price: 300000,
      deposit: 67000,
      acceptedTerms: 'شروط قياسية',
      cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
      customerName: 'عميل ثاني',
      customerPhone: '07802223344',
      guestCount: 5,
    }),
  );
  const b2Data = (await db.doc(`bookings/${b2.id}`).get()).data();
  const b1DataAfter = (await db.doc(`bookings/${b1.id}`).get()).data();
  assert.equal(b2Data.deposit, 67000, 'New booking must use updated Admin deposit B');
  assert.equal(b1DataAfter.deposit, 42000, 'Existing booking must preserve historical deposit A');

  // Cleanup synthetic category settings doc so subsequent tests run cleanly
  await db.doc('settings/booking_categories_public').delete().catch(() => null);
});

test('G48-C: 4-Shift Overnight Pricing V2 + rescheduleBooking (price delta, credit due, idempotency, notifications & concurrency race)', async () => {
  const adminUid = `${RUN_ID}_adm2`;
  const ownerUid = `${RUN_ID}_own2`;
  const custAUid = `${RUN_ID}_custA`;
  const custBUid = `${RUN_ID}_custB`;
  const strangerUid = `${RUN_ID}_stranger`;
  await Promise.all([
    seedUser(adminUid, { isAdmin: true }),
    seedUser(ownerUid, { name: 'مالك شاليه شفتات' }),
    seedUser(custAUid, { name: 'ضيف أ' }),
    seedUser(custBUid, { name: 'ضيف ب' }),
    seedUser(strangerUid, { name: 'غريب' }),
  ]);

  await db.doc('settings/booking_categories_public').set(
    { chalet: { name: 'شاليه', deposit: 50000 } },
    { merge: true },
  );

  // Create 4-shift V2 venue including OVERNIGHT 'night' shift (20:00 -> 08:00 next day, endDayOffset: 1)
  const v2Pricing = {
    version: 2,
    deposit: 50000,
    timeZone: 'Asia/Baghdad',
    weekendDays: [5], // Friday
    shifts: [
      { kind: 'morning', enabled: true, startMinute: 8 * 60, endMinute: 14 * 60, endDayOffset: 0, weekdayPrice: 120000, weekendPrice: 160000 },
      { kind: 'evening', enabled: false, startMinute: 14 * 60, endMinute: 20 * 60, endDayOffset: 0, weekdayPrice: 130000, weekendPrice: 170000 },
      { kind: 'night', enabled: true, startMinute: 20 * 60, endMinute: 8 * 60, endDayOffset: 1, weekdayPrice: 180000, weekendPrice: 240000 },
      { kind: 'full_day', enabled: true, startMinute: 9 * 60, endMinute: 8 * 60, endDayOffset: 1, weekdayPrice: 280000, weekendPrice: 350000 },
    ],
  };

  const saved = await fnIndex.saveBookingVenue.run(
    callReq(ownerUid, {
      ownerId: ownerUid,
      name: `شاليه أربع فترات ${RUN_ID}`,
      location: 'هيت',
      category: 'chalet',
      pricing: v2Pricing,
      cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
      terms: 'شروط الشفتات',
      active: false,
    }),
  );
  const venueId = saved.id;
  await db.doc(`booking_venues/${venueId}`).update({ active: true, verificationStatus: 'verified' });

  const tue = futureDateForDay(2, 16); // Weekday (Tuesday)
  const fri = futureDateForDay(5, 16); // Weekend (Friday)
  const wed = futureDateForDay(3, 23); // Another Weekday (Wednesday)
  const thu = futureDateForDay(4, 23); // Contested slot for concurrency race!

  const tueNight = baghdadSlot(tue.year, tue.month, tue.day, 20 * 60, 8 * 60, 1);
  const friNight = baghdadSlot(fri.year, fri.month, fri.day, 20 * 60, 8 * 60, 1);
  const wedNight = baghdadSlot(wed.year, wed.month, wed.day, 20 * 60, 8 * 60, 1);
  const thuNight = baghdadSlot(thu.year, thu.month, thu.day, 20 * 60, 8 * 60, 1);
  const tueEveningDisabled = baghdadSlot(tue.year, tue.month, tue.day, 14 * 60, 20 * 60, 0);

  // Disabled shift must be rejected
  await assert.rejects(
    () =>
      fnIndex.requestBooking.run(
        callReq(custAUid, {
          requestId: `${RUN_ID}_disabled`,
          venueId,
          shiftId: 'evening',
          start: tueEveningDisabled.start,
          end: tueEveningDisabled.end,
          price: 130000,
          deposit: 50000,
          acceptedTerms: 'شروط الشفتات',
          cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
          customerName: 'ضيف أ',
          customerPhone: '07803334455',
          guestCount: 3,
        }),
      ),
    /طلب غير صالح/,
  );

  // Book overnight 'night' shift on Tuesday (weekday = 180,000)
  const bA = await fnIndex.requestBooking.run(
    callReq(custAUid, {
      requestId: `${RUN_ID}_night_a`,
      venueId,
      shiftId: 'night',
      start: tueNight.start,
      end: tueNight.end,
      price: 180000,
      deposit: 50000,
      acceptedTerms: 'شروط الشفتات',
      cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
      customerName: 'ضيف أ',
      customerPhone: '07803334455',
      guestCount: 3,
    }),
  );
  const bAData = (await db.doc(`bookings/${bA.id}`).get()).data();
  assert.equal(bAData.total, 180000);
  assert.equal(bAData.shiftId, 'night');

  // Simulate confirmed booking with paid=50,000 (historical deposit paid)
  await db.doc(`bookings/${bA.id}`).update({ status: 'confirmed', paid: 50000, remaining: 130000 });

  // Unauthorized stranger cannot reschedule
  await assert.rejects(
    () =>
      fnIndex.rescheduleBooking.run(
        callReq(strangerUid, {
          bookingId: bA.id,
          start: friNight.start,
          end: friNight.end,
          reason: 'محاولة غير مصرحة',
        }),
      ),
    /غير مصرح/,
  );

  // Reschedule weekday night (180k) -> Friday weekend night (240k): priceDelta = +60k, paid stays 50k, remaining = 190k
  const resUp = await fnIndex.rescheduleBooking.run(
    callReq(adminUid, {
      bookingId: bA.id,
      start: friNight.start,
      end: friNight.end,
      reason: 'نقل إلى يوم الجمعة بناءً على طلب العميل',
    }),
  );
  assert.equal(resUp.ok, true);
  assert.equal(resUp.total, 240000);
  assert.equal(resUp.remaining, 190000);
  assert.equal(resUp.priceDelta, 60000);
  assert.equal(resUp.paid, 50000);
  assert.equal(resUp.deposit, 50000);

  // Verify idempotent retry does NOT bump version or create duplicate audit/notification
  const verAfterUp = (await db.doc(`bookings/${bA.id}`).get()).data().version;
  const resIdemp = await fnIndex.rescheduleBooking.run(
    callReq(adminUid, {
      bookingId: bA.id,
      start: friNight.start,
      end: friNight.end,
      reason: 'إعادة إرسال نفس الطلب',
    }),
  );
  assert.equal(resIdemp.idempotent, true);
  assert.equal((await db.doc(`bookings/${bA.id}`).get()).data().version, verAfterUp);

  // Verify reschedule notification was written for both customer and owner
  const custNotif = await db.doc(`notifications/booking_reschedule_${bA.id}_v${verAfterUp}_${custAUid}`).get();
  const ownerNotif = await db.doc(`notifications/booking_reschedule_${bA.id}_v${verAfterUp}_${ownerUid}`).get();
  assert.equal(custNotif.exists, true);
  assert.equal(ownerNotif.exists, true);

  // Reschedule downward from Friday (240k) to Wednesday morning (120k) when paid=150,000 -> rescheduleCreditDue = 30,000, paid stays 150,000
  await db.doc(`bookings/${bA.id}`).update({ paid: 150000, remaining: 90000 });
  const wedMorning = baghdadSlot(wed.year, wed.month, wed.day, 8 * 60, 14 * 60, 0);
  const resDown = await fnIndex.rescheduleBooking.run(
    callReq(adminUid, {
      bookingId: bA.id,
      shiftId: 'morning',
      start: wedMorning.start,
      end: wedMorning.end,
      reason: 'تبديل إلى فترة صباحية أرخص',
    }),
  );
  assert.equal(resDown.total, 120000);
  assert.equal(resDown.priceDelta, -120000);
  assert.equal(resDown.remaining, 0);
  assert.equal(resDown.rescheduleCreditDue, 30000);
  assert.equal(resDown.paid, 150000, 'Historical paid must never be overwritten');

  // Create Booking B on wedNight, confirm it, then race Booking A & Booking B concurrently to thuNight!
  const bB = await fnIndex.requestBooking.run(
    callReq(custBUid, {
      requestId: `${RUN_ID}_night_b`,
      venueId,
      shiftId: 'night',
      start: wedNight.start,
      end: wedNight.end,
      price: 180000,
      deposit: 50000,
      acceptedTerms: 'شروط الشفتات',
      cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
      customerName: 'ضيف ب',
      customerPhone: '07804445566',
      guestCount: 2,
    }),
  );
  await db.doc(`bookings/${bB.id}`).update({ status: 'confirmed', paid: 50000, remaining: 130000 });

  const race = await Promise.allSettled([
    fnIndex.rescheduleBooking.run(
      callReq(custAUid, {
        bookingId: bA.id,
        shiftId: 'night',
        start: thuNight.start,
        end: thuNight.end,
        reason: 'سباق تزامن أ',
      }),
    ),
    fnIndex.rescheduleBooking.run(
      callReq(custBUid, {
        bookingId: bB.id,
        shiftId: 'night',
        start: thuNight.start,
        end: thuNight.end,
        reason: 'سباق تزامن ب',
      }),
    ),
  ]);
  const wins = race.filter((r) => r.status === 'fulfilled');
  const losses = race.filter((r) => r.status === 'rejected');
  assert.equal(wins.length, 1, 'Exactly ONE concurrent reschedule to the same slot must win');
  assert.equal(losses.length, 1, 'The other concurrent reschedule must be rejected');
  assert.match(String(losses[0].reason?.message || ''), /محجوز بالفعل/);

  // Cleanup synthetic category settings doc
  await db.doc('settings/booking_categories_public').delete().catch(() => null);
});
