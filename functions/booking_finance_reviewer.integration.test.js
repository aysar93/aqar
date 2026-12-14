// Admin & finance booking authority verification against isolated demo emulators.
// Verifies the final administrative decision: an Admin (`users/{uid}.isAdmin === true`)
// can execute all booking actions (including confirmPayment, rejectPayment, settleRefund,
// settleOwner, getBookingFinancePreview) directly without `canReviewBookingPayments`,
// while parties to the booking (owner, customer, venue staff) remain strictly blocked
// even if they hold `isAdmin` or `canReviewBookingPayments`.
const {test, before} = require('node:test');
const assert = require('node:assert/strict');
const {initializeApp, getApps} = require('firebase-admin/app');
const {getFirestore} = require('firebase-admin/firestore');
if (process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8185' ||
    process.env.FIREBASE_STORAGE_EMULATOR_HOST !== '127.0.0.1:9198' ||
    process.env.GCLOUD_PROJECT !== 'demo-aqar') {
  throw Error('Isolated demo emulators required');
}
if (!getApps().length) initializeApp({projectId: 'demo-aqar', storageBucket: 'demo-aqar.appspot.com'});
const db = getFirestore();
const f = require('./booking_functions');
const call = (name, uid, data) => f[name].run({auth: {uid}, data});

const RUN = `${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`;
const U = k => `adm_${RUN}_${k}`;
const users = {
  admin: U('admin'),
  blockedAdmin: U('blocked_admin'),
  reviewer: U('reviewer'),
  owner: U('owner'),
  customer: U('customer'),
  staff: U('staff'),
  stranger: U('stranger'),
};
const venueId = U('venue');
const cp = {freeCancellationHours: 24, lateRefundPercent: 20};

async function rejectsWith(promise, reason) {
  await assert.rejects(promise, e => {
    assert.equal(e.code, 'failed-precondition');
    assert.equal(e.details?.reason, reason, `expected reason ${reason}, got ${e.details?.reason} (${e.message})`);
    assert.doesNotMatch(String(e.message), /^\s*$/);
    return true;
  });
}

async function seedBooking(key, status, extra = {}) {
  const id = U(key);
  await db.doc(`bookings/${id}`).set({
    venueId,
    ownerId: users.owner,
    customerId: users.customer,
    customerName: 'زبون تجريبي',
    ownerName: 'مالك تجريبي',
    venueName: 'مكان تجريبي',
    status,
    total: 100000,
    deposit: 25000,
    paid: 0,
    remaining: 100000,
    commissionBps: 1000,
    commissionBasis: 'deposit',
    cancellationPolicy: cp,
    version: 3,
    transactionNumber: `tx_${key}`,
    receiptPath: `booking_receipts/${id}/${users.customer}/1.jpg`,
    start: Date.now() + 86400000,
    end: Date.now() + 90000000,
    ...extra,
  });
  return id;
}

before(async () => {
  const base = {phone: '07700000000', isBlocked: false};
  // Admin WITHOUT canReviewBookingPayments — must execute all booking actions directly.
  await db.doc(`users/${users.admin}`).set({...base, name: 'admin', isAdmin: true, canReviewBookingPayments: false});
  await db.doc(`users/${users.blockedAdmin}`).set({...base, name: 'blockedAdmin', isAdmin: true, isBlocked: true});
  // Dedicated non-admin finance reviewer still supported.
  await db.doc(`users/${users.reviewer}`).set({...base, name: 'reviewer', isAdmin: false, canReviewBookingPayments: true});
  await db.doc(`users/${users.stranger}`).set({...base, name: 'stranger', isAdmin: false, canReviewBookingPayments: false});
  // Owner, customer and staff deliberately given isAdmin + canReviewBookingPayments:
  // they MUST still be blocked from confirming/settling their own booking.
  await db.doc(`users/${users.owner}`).set({...base, name: 'owner', isAdmin: true, canReviewBookingPayments: true});
  await db.doc(`users/${users.customer}`).set({...base, name: 'customer', isAdmin: true, canReviewBookingPayments: true});
  await db.doc(`users/${users.staff}`).set({...base, name: 'staff', isAdmin: true, canReviewBookingPayments: true});
  await db.doc(`booking_venues/${venueId}`).set({ownerId: users.owner, name: 'admin venue', active: true});
  await db.doc(`booking_venue_staff/${venueId}_${users.staff}`).set({
    venueId, userId: users.staff, ownerId: users.owner, scopes: ['bookings', 'checkin'],
  });
});

test('admin without canReviewBookingPayments executes full lifecycle: approve, confirmPayment, arrive, complete, settleOwner', async () => {
  const id = await seedBooking('full_lifecycle', 'requested');

  // Admin approves initial request
  assert.deepEqual(await call('actOnBooking', users.admin, {bookingId: id, action: 'approve'}), {ok: true});
  assert.equal((await db.doc(`bookings/${id}`).get()).data().status, 'held');

  // Cannot confirm before customer uploads receipt
  await rejectsWith(call('actOnBooking', users.admin, {bookingId: id, action: 'confirmPayment'}), 'not_awaiting_payment_review');

  // Simulate customer payment upload
  await db.doc(`bookings/${id}`).update({status: 'payment_review', version: 2});

  // Concurrent confirmPayment by Admin succeeds once and blocks duplicate
  const attempts = await Promise.allSettled([1, 2].map(() =>
    call('actOnBooking', users.admin, {bookingId: id, action: 'confirmPayment'})));
  assert.equal(attempts.filter(x => x.status === 'fulfilled').length, 1);
  const rejected = attempts.find(x => x.status === 'rejected').reason;
  assert.equal(rejected.code, 'failed-precondition');
  assert.equal(rejected.details?.reason, 'already_reviewed');

  const afterConfirm = (await db.doc(`bookings/${id}`).get()).data();
  assert.equal(afterConfirm.status, 'confirmed');
  assert.equal(afterConfirm.paid, 25000);
  assert.equal(afterConfirm.remaining, 75000);
  assert.equal(afterConfirm.reviewedBy, users.admin);

  const ledgerConfirm = await db.collection('booking_ledger').where('bookingId', '==', id).get();
  assert.equal(ledgerConfirm.size, 1);
  assert.equal(ledgerConfirm.docs[0].data().actorUid, users.admin);
  assert.equal(ledgerConfirm.docs[0].data().action, 'confirmPayment');

  // Fast-forward to active stay window so Admin can arrive, then past end to complete -> settleOwner
  await db.doc(`bookings/${id}`).update({start: Date.now() - 1000, end: Date.now() + 60000});
  await call('actOnBooking', users.admin, {bookingId: id, action: 'arrive'});
  await db.doc(`bookings/${id}`).update({end: Date.now() - 1000});
  await call('actOnBooking', users.admin, {bookingId: id, action: 'complete'});

  const preview = await call('getBookingFinancePreview', users.admin, {bookingId: id, action: 'settleOwner'});
  assert.equal(preview.amount, 22500);
  await call('actOnBooking', users.admin, {bookingId: id, action: 'settleOwner', settlementReference: 'ADMIN-SETTLE-1'});

  const afterSettle = (await db.doc(`bookings/${id}`).get()).data();
  assert.equal(afterSettle.ownerSettlementStatus, 'settled');
  assert.equal(afterSettle.ownerSettledBy, users.admin);

  const audit = await db.collection('booking_action_audit').where('bookingId', '==', id).get();
  const confirmAudit = audit.docs.filter(d => d.data().action === 'confirmPayment');
  assert.equal(confirmAudit.length, 1);
  assert.equal(confirmAudit[0].data().actorUid, users.admin);
});

test('admin executes rejectPayment and cancel_requested confirmPayment + settleRefund directly', async () => {
  const rejId = await seedBooking('reject_pay', 'payment_review');
  await call('actOnBooking', users.admin, {bookingId: rejId, action: 'rejectPayment', reason: 'إيصال غير واضح'});
  const rejDoc = (await db.doc(`bookings/${rejId}`).get()).data();
  assert.equal(rejDoc.status, 'payment_rejected');
  assert.equal(rejDoc.reviewedBy, users.admin);

  const cancelId = await seedBooking('cancel_req', 'cancel_requested', {
    cancelledAt: Date.now(), cancellationByVenue: true,
  });
  await call('actOnBooking', users.admin, {bookingId: cancelId, action: 'confirmPayment'});
  const afterCancelConfirm = (await db.doc(`bookings/${cancelId}`).get()).data();
  assert.equal(afterCancelConfirm.status, 'cancelled');
  assert.equal(afterCancelConfirm.refundStatus, 'pending');
  assert.equal(afterCancelConfirm.reviewedBy, users.admin);

  const preview = await call('getBookingFinancePreview', users.admin, {bookingId: cancelId, action: 'settleRefund'});
  assert.equal(preview.amount, 25000);
  await call('actOnBooking', users.admin, {bookingId: cancelId, action: 'settleRefund', refundReference: 'ADMIN-REF-1'});
  const afterRefund = (await db.doc(`bookings/${cancelId}`).get()).data();
  assert.equal(afterRefund.refundStatus, 'settled');
  assert.equal(afterRefund.refundSettledBy, users.admin);
});

test('owner, customer, and venue staff remain strictly blocked from confirming/settling their own booking even with isAdmin', async () => {
  const id = await seedBooking('parties_block', 'payment_review');
  await rejectsWith(call('actOnBooking', users.owner, {bookingId: id, action: 'confirmPayment'}), 'reviewer_is_owner');
  await rejectsWith(call('actOnBooking', users.customer, {bookingId: id, action: 'confirmPayment'}), 'reviewer_is_customer');
  await rejectsWith(call('actOnBooking', users.staff, {bookingId: id, action: 'confirmPayment'}), 'reviewer_is_venue_staff');
  assert.equal((await db.doc(`bookings/${id}`).get()).data().status, 'payment_review');

  // Customer also blocked from approving their own booking request even if isAdmin
  const reqId = await seedBooking('cust_self_req', 'requested');
  await assert.rejects(call('actOnBooking', users.customer, {bookingId: reqId, action: 'approve'}));
});

test('client-supplied admin/finance flags and blocked admins are rejected by server source of truth', async () => {
  const id = await seedBooking('spoof_check', 'payment_review');
  // Unprivileged user passing fake isAdmin/canReviewBookingPayments flags in payload
  await rejectsWith(call('actOnBooking', users.stranger, {
    bookingId: id,
    action: 'confirmPayment',
    isAdmin: true,
    admin: true,
    canReviewBookingPayments: true,
  }), 'admin_or_finance_required');

  // Blocked Admin rejected with permission-denied
  await assert.rejects(
    call('actOnBooking', users.blockedAdmin, {bookingId: id, action: 'confirmPayment'}),
    e => e.code === 'permission-denied',
  );
  assert.equal((await db.doc(`bookings/${id}`).get()).data().status, 'payment_review');
});

test('non-admin dedicated finance reviewer still works when independent', async () => {
  const id = await seedBooking('fin_compat', 'payment_review');
  await call('actOnBooking', users.reviewer, {bookingId: id, action: 'confirmPayment'});
  const after = (await db.doc(`bookings/${id}`).get()).data();
  assert.equal(after.status, 'confirmed');
  assert.equal(after.reviewedBy, users.reviewer);
});
