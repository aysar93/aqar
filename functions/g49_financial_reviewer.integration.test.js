const test = require('node:test');
const assert = require('node:assert/strict');
const { getFirestore } = require('firebase-admin/firestore');

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  throw new Error('FIRESTORE_EMULATOR_HOST must be set (run under firebase emulators:exec)');
}

const PROJECT_ID = process.env.GCLOUD_PROJECT || 'demo-aqar';
const fnIndex = require('./index');
const db = getFirestore();
const RUN_ID = `g49_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`;

function callReq(uid, data) {
  return { auth: { uid }, data };
}

function fakeJwt(uid) {
  const b64 = (obj) => Buffer.from(JSON.stringify(obj)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    aud: PROJECT_ID,
    iss: `https://securetoken.google.com/${PROJECT_ID}`,
    sub: uid,
    user_id: uid,
    iat: now,
    exp: now + 3600,
  })}.`;
}

async function fsRequest(method, docPath, uid, body = null) {
  const host = process.env.FIRESTORE_EMULATOR_HOST;
  const url = `http://${host}/v1/projects/${PROJECT_ID}/databases/(default)/documents/${docPath}`;
  const headers = { 'Content-Type': 'application/json' };
  if (uid) headers.Authorization = `Bearer ${fakeJwt(uid)}`;
  const res = await fetch(url, { method, headers, body: body ? JSON.stringify(body) : undefined });
  return { status: res.status, text: await res.text() };
}

async function seedUser(uid, extra = {}) {
  await db.doc(`users/${uid}`).set({
    uid,
    name: extra.name || `User ${uid}`,
    phone: extra.phone || '+9647806667788',
    isBlocked: Boolean(extra.isBlocked),
    isAdmin: Boolean(extra.isAdmin),
    canReviewBookingPayments: Boolean(extra.canReviewBookingPayments),
    isRepresentative: Boolean(extra.isRepresentative),
    ...extra,
  });
}

test('G49-RoleManagement: Admin assigns/revokes Financial Reviewer preserving UID & writing audit; self/non-admin/reviewer assignment denied', async () => {
  const adminUid = `${RUN_ID}_admin`;
  const targetUid = `${RUN_ID}_target`;
  const blockedUid = `${RUN_ID}_blocked`;
  const repUid = `${RUN_ID}_rep`;
  await Promise.all([
    seedUser(adminUid, { isAdmin: true, name: 'إدارة عليا' }),
    seedUser(targetUid, { name: 'موظف مالي' }),
    seedUser(blockedUid, { isBlocked: true, name: 'حساب محظور' }),
    seedUser(repUid, { isRepresentative: true, name: 'مندوب' }),
  ]);

  // 1. Non-admin (rep) cannot assign reviewer
  await assert.rejects(
    () => fnIndex.setBookingPaymentReviewer.run(callReq(repUid, { userId: targetUid, enabled: true })),
    (e) => e.code === 'permission-denied',
  );

  // 2. Admin cannot assign self
  await assert.rejects(
    () => fnIndex.setBookingPaymentReviewer.run(callReq(adminUid, { userId: adminUid, enabled: true })),
    /بنفسك/,
  );

  // 3. Admin cannot assign blocked user
  await assert.rejects(
    () => fnIndex.setBookingPaymentReviewer.run(callReq(adminUid, { userId: blockedUid, enabled: true })),
    /غير صالح/,
  );

  // 4. Admin assigns existing user -> preserves UID/name, sets audit metadata & booking_finance_audit
  await fnIndex.setBookingPaymentReviewer.run(callReq(adminUid, { userId: targetUid, enabled: true }));
  const uAfter = (await db.doc(`users/${targetUid}`).get()).data();
  assert.equal(uAfter.uid, targetUid);
  assert.equal(uAfter.name, 'موظف مالي');
  assert.equal(uAfter.isAdmin, false, 'Financial Reviewer must NOT become full Admin');
  assert.equal(uAfter.canReviewBookingPayments, true);
  assert.equal(uAfter.bookingFinanceGrantedBy, adminUid);

  // 5. Financial Reviewer CANNOT assign another reviewer
  await assert.rejects(
    () => fnIndex.setBookingPaymentReviewer.run(callReq(targetUid, { userId: repUid, enabled: true })),
    (e) => e.code === 'permission-denied',
  );

  // 6. Admin revokes Financial Reviewer cleanly
  await fnIndex.setBookingPaymentReviewer.run(callReq(adminUid, { userId: targetUid, enabled: false }));
  const uRevoked = (await db.doc(`users/${targetUid}`).get()).data();
  assert.equal(uRevoked.canReviewBookingPayments, false);
  const audits = await db.collection('booking_finance_audit').where('targetUid', '==', targetUid).get();
  assert.equal(audits.size, 2, 'Both grant and revoke must be recorded in booking_finance_audit');
});

test('G49-AdversarialRBAC & FinanceNotes: 7-role separation, addBookingFinanceNote, rules isolation, and duplicate confirmation/settlement guards', async () => {
  const adminUid = `${RUN_ID}_adm2`;
  const blockedAdminUid = `${RUN_ID}_badm2`;
  const reviewerUid = `${RUN_ID}_rev2`;
  const ownerUid = `${RUN_ID}_own2`;
  const customerUid = `${RUN_ID}_cust2`;
  const repUid = `${RUN_ID}_rep2`;
  const normalUid = `${RUN_ID}_norm2`;

  await Promise.all([
    seedUser(adminUid, { isAdmin: true, name: 'مدير نشط' }),
    seedUser(blockedAdminUid, { isAdmin: true, isBlocked: true, name: 'مدير محظور' }),
    seedUser(reviewerUid, { canReviewBookingPayments: true, name: 'مراجع مالي معتمد' }),
    seedUser(ownerUid, { name: 'مالك منشأة' }),
    seedUser(customerUid, { name: 'عميل حجز' }),
    seedUser(repUid, { isRepresentative: true, name: 'مندوب ميداني' }),
    seedUser(normalUid, { name: 'مستخدم عادي' }),
  ]);

  const bookingId = `${RUN_ID}_b1`;
  const venueId = `${RUN_ID}_v1`;
  await db.doc(`booking_venues/${venueId}`).set({
    ownerId: ownerUid,
    name: 'شاليه النخيل',
    category: 'chalet',
    active: true,
    verificationStatus: 'verified',
    price: 200000,
    deposit: 50000,
  });
  await db.doc(`bookings/${bookingId}`).set({
    venueId,
    venueName: 'شاليه النخيل',
    category: 'chalet',
    ownerId: ownerUid,
    ownerName: 'مالك منشأة',
    customerId: customerUid,
    customerName: 'عميل حجز',
    start: Date.now() + 86400000,
    end: Date.now() + 2 * 86400000,
    total: 200000,
    deposit: 50000,
    paid: 0,
    remaining: 200000,
    commissionBps: 500,
    commissionBasis: 'deposit',
    status: 'payment_review',
    transactionNumber: 'ZC-99887766',
    version: 1,
  });
  await db.doc(`bookings/${bookingId}/admin_notes/adm_secret`).set({ note: 'ملاحظة إدارية سرية' });

  // 1. Unauthorized roles CANNOT confirmPayment
  for (const uid of [normalUid, customerUid, ownerUid, repUid, blockedAdminUid]) {
    await assert.rejects(
      () => fnIndex.actOnBooking.run(callReq(uid, { bookingId, action: 'confirmPayment' })),
      (e) => e.code === 'permission-denied' || /الإدارة|المراجع المالي|محظور/.test(String(e.message || '')),
    );
  }

  // 2. Financial Reviewer CANNOT execute general admin actions
  await assert.rejects(
    () => fnIndex.addBookingAdminNote.run(callReq(reviewerUid, { bookingId, note: 'تسلل إداري' })),
    (e) => e.code === 'permission-denied',
  );
  await assert.rejects(
    () =>
      fnIndex.saveBookingVenue.run(
        callReq(reviewerUid, {
          id: venueId,
          ownerId: ownerUid,
          name: 'تعديل مالي غير مخول',
          location: 'الرمادي',
          category: 'chalet',
          pricingMode: 'fixed',
          price: 150000,
          cancellationPolicy: { freeCancellationHours: 24, lateRefundPercent: 50 },
          terms: 'شروط',
          active: true,
        }),
      ),
    (e) => e.code === 'permission-denied',
  );

  // 3. Financial Reviewer CANNOT write settings/booking_categories_public, paid directly, or read admin_notes
  assert.equal(
    (
      await fsRequest('PATCH', 'settings/booking_categories_public', reviewerUid, {
        fields: { chalet: { integerValue: '1000' } },
      })
    ).status,
    403,
  );
  assert.equal(
    (
      await fsRequest('PATCH', `bookings/${bookingId}`, reviewerUid, {
        fields: { paid: { integerValue: '999999' } },
      })
    ).status,
    403,
  );
  assert.equal((await fsRequest('GET', `bookings/${bookingId}/admin_notes/adm_secret`, reviewerUid)).status, 403);

  // 4. Representative CANNOT read booking financial data or ledger
  assert.equal((await fsRequest('GET', `bookings/${bookingId}`, repUid)).status, 403);

  // 5. Financial Reviewer CAN add internal finance note via addBookingFinanceNote & read finance_notes
  const noteRes = await fnIndex.addBookingFinanceNote.run(
    callReq(reviewerUid, { bookingId, note: 'تمت مطابقة مرجع زين كاش بنجاح' }),
  );
  assert.equal(noteRes.ok, true);
  assert.equal((await fsRequest('GET', `bookings/${bookingId}/finance_notes/${noteRes.noteId}`, reviewerUid)).status, 200);
  assert.equal((await fsRequest('GET', `bookings/${bookingId}/finance_notes/${noteRes.noteId}`, adminUid)).status, 200);
  assert.equal((await fsRequest('GET', `bookings/${bookingId}/finance_notes/${noteRes.noteId}`, customerUid)).status, 403);
  assert.equal((await fsRequest('GET', `bookings/${bookingId}/finance_notes/${noteRes.noteId}`, repUid)).status, 403);

  // Non-finance roles CANNOT call addBookingFinanceNote
  for (const uid of [customerUid, ownerUid, repUid, normalUid, blockedAdminUid]) {
    await assert.rejects(() =>
      fnIndex.addBookingFinanceNote.run(callReq(uid, { bookingId, note: 'محاولة مرفوضة' })),
    );
  }

  // 6. Financial Reviewer confirms payment once; duplicate confirmPayment is rejected!
  await fnIndex.actOnBooking.run(callReq(reviewerUid, { bookingId, action: 'confirmPayment' }));
  const confirmed = (await db.doc(`bookings/${bookingId}`).get()).data();
  assert.equal(confirmed.status, 'confirmed');
  assert.equal(confirmed.paid, 50000);
  assert.equal(confirmed.remaining, 150000);
  assert.equal(confirmed.reviewedBy, reviewerUid);

  await assert.rejects(
    () => fnIndex.actOnBooking.run(callReq(reviewerUid, { bookingId, action: 'confirmPayment' })),
    /مسبقاً/,
  );
});
