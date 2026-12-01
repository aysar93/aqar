const { test } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');

if (
  process.env.GCLOUD_PROJECT !== 'demo-aqar' ||
  process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8185'
) {
  throw Error('Isolated demo-aqar emulator on 127.0.0.1:8185 required');
}

initializeApp({ projectId: 'demo-aqar', storageBucket: 'demo-aqar.appspot.com' });
const db = getFirestore();
const f = require('./booking_functions');

const call = (name, uid, data) => f[name].run({ auth: { uid, token: {} }, data });

async function seedActors(prefix) {
  const owner = `${prefix}_owner`;
  const customer = `${prefix}_customer`;
  await db.doc(`users/${owner}`).set({
    name: 'مالك الشاليه',
    phone: '+9647700000001',
    isBlocked: false,
  });
  await db.doc(`users/${customer}`).set({
    name: 'زبون الحجز',
    phone: '+9647700000002',
    isBlocked: false,
  });
  return { owner, customer };
}

test('requestBooking validates active venue, self-booking, trimmed terms, price/deposit tampering, and valid booking', async () => {
  const prefix = `rb_${Date.now()}`;
  const { owner, customer } = await seedActors(prefix);
  const venueId = `${prefix}_venue`;
  const cancellationPolicy = { freeCancellationHours: 24, lateRefundPercent: 50 };
  const start = Date.now() + 3 * 86400000;
  const end = start + 8 * 3600000;

  await db.doc(`booking_venues/${venueId}`).set({
    ownerId: owner,
    name: 'شاليه النخيل',
    location: 'الرمادي',
    category: 'chalet',
    pricingMode: 'fixed',
    price: 200000,
    deposit: 50000,
    terms: 'الالتزام بالهدوء',
    cancellationPolicy,
    active: false,
  });

  const basePayload = {
    venueId,
    start,
    end,
    price: 200000,
    deposit: 50000,
    acceptedTerms: 'الالتزام بالهدوء',
    cancellationPolicy,
    guestName: 'أحمد علي',
    guestPhone: '07701234567',
    guestCount: 4,
  };

  // 1. Inactive venue rejected with explicit message
  await assert.rejects(
    call('requestBooking', customer, { ...basePayload, requestId: 'inactive_1' }),
    (err) => /غير متاح للحجز/.test(err.message),
  );

  // Activate venue
  await db.doc(`booking_venues/${venueId}`).update({ active: true });

  // 2. Owner booking own venue rejected with explicit message
  await assert.rejects(
    call('requestBooking', owner, { ...basePayload, requestId: 'own_1' }),
    (err) => /مكانك الخاص/.test(err.message),
  );

  // 3. Price tampering rejected
  await assert.rejects(
    call('requestBooking', customer, {
      ...basePayload,
      requestId: 'tamper_price',
      price: 150000,
    }),
    (err) => /راجع السعر/.test(err.message),
  );

  // 4. Deposit tampering rejected
  await assert.rejects(
    call('requestBooking', customer, {
      ...basePayload,
      requestId: 'tamper_deposit',
      deposit: 25000,
    }),
    (err) => /راجع الأسعار والشروط الحالية/.test(err.message),
  );

  // 5. Valid booking with trimmed terms succeeds
  const res = await call('requestBooking', customer, {
    ...basePayload,
    requestId: 'valid_trimmed',
    acceptedTerms: '  الالتزام بالهدوء  ',
  });
  assert.equal(res.id, `${customer}_valid_trimmed`);
  const created = (await db.doc(`bookings/${res.id}`).get()).data();
  assert.equal(created.total, 200000);
  assert.equal(created.deposit, 50000);
  assert.equal(created.status, 'requested');
});

test('requestBooking resolves categoryDeposit for legacy venue without explicit deposit and defaults to 50000 otherwise', async () => {
  const prefix = `rb_cat_${Date.now()}`;
  const { owner, customer } = await seedActors(prefix);
  const cancellationPolicy = { freeCancellationHours: 24, lateRefundPercent: 50 };
  const start = Date.now() + 5 * 86400000;
  const end = start + 8 * 3600000;

  // Legacy farm without explicit deposit while categoryDeposit = 75000
  const farmId = `${prefix}_farm`;
  await db.doc('settings/booking_categories').set({
    farm: { deposit: 75000 },
  }, { merge: true });
  await db.doc(`booking_venues/${farmId}`).set({
    ownerId: owner,
    name: 'مزرعة قديمة',
    location: 'الفلوجة',
    category: 'farm',
    pricingMode: 'fixed',
    price: 300000,
    terms: 'شروط المزرعة',
    cancellationPolicy,
    active: true,
  });

  // Rejects blind 50000 fallback when categoryDeposit is 75000
  await assert.rejects(
    call('requestBooking', customer, {
      venueId: farmId,
      requestId: 'cat_wrong_50k',
      start,
      end,
      price: 300000,
      deposit: 50000,
      acceptedTerms: 'شروط المزرعة',
      cancellationPolicy,
      guestName: 'أحمد علي',
      guestPhone: '07701234567',
      guestCount: 3,
    }),
    (err) => /راجع الأسعار والشروط الحالية/.test(err.message),
  );

  // Accepts actual categoryDeposit = 75000
  const farmRes = await call('requestBooking', customer, {
    venueId: farmId,
    requestId: 'cat_ok_75k',
    start,
    end,
    price: 300000,
    deposit: 75000,
    acceptedTerms: 'شروط المزرعة',
    cancellationPolicy,
    guestName: 'أحمد علي',
    guestPhone: '07701234567',
    guestCount: 3,
  });
  assert.equal((await db.doc(`bookings/${farmRes.id}`).get()).data().deposit, 75000);

  // Legacy 'other' venue without deposit and without categoryDeposit defaults to 50000
  await db.doc('settings/booking_categories').set({ other: null }, { merge: true });
  const otherId = `${prefix}_other`;
  await db.doc(`booking_venues/${otherId}`).set({
    ownerId: owner,
    name: 'مكان افتراضي',
    location: 'هيت',
    category: 'other',
    pricingMode: 'fixed',
    price: 180000,
    terms: 'شروط عامة',
    cancellationPolicy,
    active: true,
  });

  await assert.rejects(
    call('requestBooking', customer, {
      venueId: otherId,
      requestId: 'default_wrong_40k',
      start,
      end,
      price: 180000,
      deposit: 40000,
      acceptedTerms: 'شروط عامة',
      cancellationPolicy,
      guestName: 'أحمد علي',
      guestPhone: '07701234567',
      guestCount: 2,
    }),
  );

  const otherRes = await call('requestBooking', customer, {
    venueId: otherId,
    requestId: 'default_ok_50k',
    start,
    end,
    price: 180000,
    deposit: 50000,
    acceptedTerms: 'شروط عامة',
    cancellationPolicy,
    guestName: 'أحمد علي',
    guestPhone: '07701234567',
    guestCount: 2,
  });
  assert.equal((await db.doc(`bookings/${otherRes.id}`).get()).data().deposit, 50000);
});
