'use strict';

// G47 Critical & High Security Fixes Integration Suite (Emulator only: demo-aqar @ 127.0.0.1:8185)
const { test, before } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');

if (process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8185' || process.env.GCLOUD_PROJECT !== 'demo-aqar') {
  throw Error('Isolated demo-aqar Firestore emulator required');
}
// Isolated local test-only HMAC secret (never used in production or committed as a real secret)
process.env.IDENTITY_HASH_HMAC_KEY = process.env.IDENTITY_HASH_HMAC_KEY || 'isolated-demo-emulator-hmac-test-key-2026';

const indexExports = require('./index');
if (!getApps().length) initializeApp({ projectId: 'demo-aqar' });

const db = getFirestore();
const { Timestamp } = require('firebase-admin/firestore');
const {
  _deleteUserAccountCore: deleteUserAccountCore,
  _completeFederatedSignInCore: completeFederatedSignInCore,
} = require('./account_functions');
const { _internals: pushInternals } = require('./aqar_push_delivery');
const { hmacDocId, sha256Hex } = require('./identity_policy');
const rf = require('./representative_functions');

const FS_BASE = 'http://127.0.0.1:8185/v1/projects/demo-aqar/databases/(default)/documents';
const RUN = `${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`;
const U = k => `g47_${RUN}_${k}`;
const call = (name, uid, data) => rf[name].run({ auth: { uid }, data });

function emulatorJwt(uid) {
  const b64u = o => Buffer.from(JSON.stringify(o)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${b64u({ alg: 'none', typ: 'JWT' })}.${b64u({
    iss: 'https://securetoken.google.com/demo-aqar',
    aud: 'demo-aqar',
    auth_time: now,
    user_id: uid,
    sub: uid,
    iat: now,
    exp: now + 3600,
    firebase: { sign_in_provider: 'password' },
  })}.`;
}

async function fsRequest(method, docPath, uid, body = null) {
  const res = await fetch(`${FS_BASE}/${docPath}`, {
    method,
    headers: {
      ...(body ? { 'Content-Type': 'application/json' } : {}),
      ...(uid ? { Authorization: `Bearer ${emulatorJwt(uid)}` } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  return res.status;
}

const uids = {
  adminA: U('admin_a'),
  adminB: U('admin_b'),
  blocked: U('blocked'),
  tempBlocked: U('temp_blocked'),
  suspended: U('suspended'),
  activeUser: U('active'),
  repUser: U('rep'),
  bookingFin: U('bk_fin'),
  repFin: U('rep_fin'),
  owner: U('owner'),
};

function makeFakeAuth(records) {
  return {
    async getUser(uid) {
      if (!records.has(uid)) {
        const err = new Error('not found');
        err.code = 'auth/user-not-found';
        throw err;
      }
      return records.get(uid);
    },
    async revokeRefreshTokens() {},
    async deleteUser(uid) {
      records.delete(uid);
    },
  };
}

before(async () => {
  await db.doc(`users/${uids.adminA}`).set({ name: 'مدير أ', isAdmin: true, isBlocked: false });
  await db.doc(`users/${uids.adminB}`).set({ name: 'مدير ب', isAdmin: true, isBlocked: false });
  await db.doc(`users/${uids.blocked}`).set({
    name: 'محظور',
    phone: '+9647801000001',
    phoneNormalized: '+9647801000001',
    email: 'blocked@aqar.test',
    isAdmin: false,
    isBlocked: true,
  });
  await db.doc(`users/${uids.tempBlocked}`).set({
    name: 'محظور مؤقت',
    isAdmin: false,
    isBlocked: false,
    blockedUntilMs: Date.now() + 86400000,
  });
  await db.doc(`users/${uids.suspended}`).set({
    name: 'موقوف للمراجعة',
    isAdmin: false,
    isBlocked: false,
    accountStatus: 'under_review',
  });
  await db.doc(`users/${uids.activeUser}`).set({
    name: 'مستخدم نشط',
    phone: '+9647801000002',
    phoneNormalized: '+9647801000002',
    isAdmin: false,
    isBlocked: false,
  });
  await db.doc(`users/${uids.repUser}`).set({ name: 'مندوب', isAdmin: false, isBlocked: false });
  await db.doc(`users/${uids.bookingFin}`).set({ name: 'مالية الحجوزات', isAdmin: false, isBlocked: false, canReviewBookingPayments: true });
  await db.doc(`users/${uids.repFin}`).set({ name: 'مالية المندوبين', isAdmin: false, isBlocked: false, canManageRepresentativeFinance: true });
  await db.doc(`users/${uids.owner}`).set({ name: 'مالك', phone: '+9647801000009', isAdmin: false, isBlocked: false });

  await db.doc('representative_areas/ramadi').set({
    areaId: 'ramadi',
    nameAr: 'الرمادي',
    active: true,
    assignedRepIds: [],
  });
  await db.doc('representative_areas/fallujah').set({
    areaId: 'fallujah',
    nameAr: 'الفلوجة',
    active: true,
    assignedRepIds: [],
  });
  await db.doc('representative_settings/config').set({
    currency: 'IQD',
    rateVersion: 1,
    commissionRates: { office: 5000, chalet: 7500, farm: 7500, hall: 10000 },
    defaultMonthlyTarget: 30,
  });
  await db.doc('settings/app_settings').set({ allowNotifications: true });
  await db.doc('push_bridge_config/rollout').set({ mode: 'paused', legacyIngressCoordinated: false });
});

test('C-2 Push Pipeline: single export, fixed idempotencyKey, audit fields without tokens, retry recovery & no duplicate push', async () => {
  assert.equal(indexExports.sendNotificationToUser, undefined, 'duplicate legacy trigger must be retired');
  assert.ok(indexExports.deliverAqarPushNotification, 'official deliverAqarPushNotification must remain exported');

  const notifId = `g47_push_${RUN}`;
  const targetUid = uids.activeUser;
  const fakeToken = `fcm-token-${RUN}-123456789012345`;
  await db.doc(`users/${targetUid}`).update({ fcmToken: fakeToken, notificationsEnabled: true });
  await db.doc(`notifications/${notifId}`).set({
    notificationId: notifId,
    userId: targetUid,
    type: 'booking',
    bookingId: `bk_${RUN}`,
    title: 'تحديث',
    message: 'تم الحجز',
    deliveryType: 'external',
    readBy: [],
  });

  const snapAfter = await db.doc(`notifications/${notifId}`).get();
  const fakeBefore = { exists: false, id: notifId, data: () => undefined };

  // 1. Provider transient failure -> review_required (no accepted delivery yet)
  let attempts = 0;
  const failRes = await pushInternals.processAqarPushEvent(
    { params: { notificationId: notifId }, data: { before: fakeBefore, after: snapAfter } },
    {
      db,
      sendFcm: async () => {
        attempts++;
        const e = new Error('unavailable');
        e.code = 'messaging/internal-error';
        throw e;
      },
    },
  );
  assert.equal(failRes.delivered, 0);
  assert.equal(failRes.results[0].deliveryStatus, 'review_required');

  // 2. Eventarc retry after transient failure succeeds cleanly with full audit record (NO raw token!)
  const okRes = await pushInternals.processAqarPushEvent(
    { params: { notificationId: notifId }, data: { before: fakeBefore, after: snapAfter } },
    {
      db,
      sendFcm: async () => {
        attempts++;
        return `msg-${RUN}`;
      },
    },
  );
  assert.equal(okRes.delivered, 1);
  assert.equal(attempts, 2);

  // 3. Duplicate Eventarc replay or concurrent duplicate execution MUST NOT re-send!
  const dupRes = await pushInternals.processAqarPushEvent(
    { params: { notificationId: notifId }, data: { before: fakeBefore, after: snapAfter } },
    {
      db,
      sendFcm: async () => {
        attempts++;
        return `msg-dup-${RUN}`;
      },
    },
  );
  assert.equal(dupRes.delivered, 0);
  assert.equal(dupRes.results[0].deliveryStatus, 'skipped_duplicate');
  assert.equal(attempts, 2);

  // 4. Updating existing non-chat notification (read/edit) MUST NOT trigger push
  const updateRes = await pushInternals.processAqarPushEvent(
    { params: { notificationId: notifId }, data: { before: snapAfter, after: snapAfter } },
    { db, sendFcm: async () => { attempts++; return 'should-not-send'; } },
  );
  assert.equal(updateRes.delivered, 0);
  assert.equal(attempts, 2);

  const deliveryDocs = await db.collection('push_deliveries').where('notificationId', '==', notifId).get();
  assert.equal(deliveryDocs.size, 1);
  const d = deliveryDocs.docs[0].data();
  assert.equal(d.notificationId, notifId);
  assert.equal(d.recipientUid, targetUid);
  assert.equal(d.provider, 'fcm_v1');
  assert.equal(d.deliveryStatus, 'accepted');
  assert.ok(d.deliveredAt);
  assert.ok(typeof d.idempotencyKey === 'string' && d.idempotencyKey.length === 64);
  assert.equal(JSON.stringify(d).includes(fakeToken), false, 'raw token must NEVER appear in delivery logs');
});

test('H-1 Admin Account Protection: deleteUserAccount & Firestore Rules block deleting, demoting, or blocking another Admin or self', async () => {
  const authRecords = new Map([
    [uids.adminA, { uid: uids.adminA, email: 'a@aqar.test', disabled: false }],
    [uids.adminB, { uid: uids.adminB, email: 'b@aqar.test', disabled: false }],
  ]);
  const authAdmin = makeFakeAuth(authRecords);

  // Admin A cannot delete Admin B
  await assert.rejects(
    deleteUserAccountCore({ actorUid: uids.adminA, targetUid: uids.adminB, firestore: db, authAdmin }),
    e => e.code === 'permission-denied',
  );
  assert.equal((await db.doc(`users/${uids.adminB}`).get()).exists, true);

  // Admin A cannot self-delete through standard deletion flow
  await assert.rejects(
    deleteUserAccountCore({ actorUid: uids.adminA, targetUid: uids.adminA, firestore: db, authAdmin }),
    e => e.code === 'permission-denied',
  );
  assert.equal((await db.doc(`users/${uids.adminA}`).get()).exists, true);

  // Firestore Rules block Admin A from demoting/blocking Admin B or self via PATCH or deleting via DELETE
  assert.equal(
    await fsRequest('PATCH', `users/${uids.adminB}?updateMask.fieldPaths=isAdmin`, uids.adminA, {
      fields: { isAdmin: { booleanValue: false } },
    }),
    403,
  );
  assert.equal(
    await fsRequest('PATCH', `users/${uids.adminA}?updateMask.fieldPaths=isAdmin`, uids.adminA, {
      fields: { isAdmin: { booleanValue: false } },
    }),
    403,
  );
  assert.equal(await fsRequest('DELETE', `users/${uids.adminB}`, uids.adminA), 403);
  assert.equal(await fsRequest('DELETE', `users/${uids.adminA}`, uids.adminA), 403);

  // Security audit log recorded rejected attempts
  const audits = await db.collection('account_security_audit').where('targetUid', '==', uids.adminB).get();
  assert.ok(audits.size >= 1);
});

test('H-2 Ban Evasion Prevention: blocked, temp-blocked, and under-review users cannot self-delete; active users can', async () => {
  const crypto = require('node:crypto');
  const blockedPhoneHash = crypto.createHash('sha256').update('+9647801000001').digest('hex');
  await db.doc(`phone_login_index/${blockedPhoneHash}`).set({
    uid: uids.blocked,
    phone: '+9647801000001',
    status: 'active',
  });

  const disabledUser = U('disabled_user');
  const modSuspUser = U('mod_susp_user');
  const statusReviewUser = U('status_review_user');
  const tempTsUser = U('temp_ts_user');
  const expiredTempUser = U('expired_temp_user');

  await db.doc(`users/${disabledUser}`).set({
    name: 'معطل',
    phone: '+9647801000011',
    isAdmin: false,
    isBlocked: false,
    disabled: true,
  });
  await db.doc(`users/${modSuspUser}`).set({
    name: 'موقوف إشرافياً',
    phone: '+9647801000012',
    isAdmin: false,
    isBlocked: false,
    moderationStatus: 'suspended',
  });
  await db.doc(`users/${statusReviewUser}`).set({
    name: 'مراجعة حالة',
    phone: '+9647801000013',
    isAdmin: false,
    isBlocked: false,
    status: 'under_review',
  });
  await db.doc(`users/${tempTsUser}`).set({
    name: 'محظور مؤقت Timestamp',
    phone: '+9647801000014',
    isAdmin: false,
    isBlocked: true,
    blockedUntil: Timestamp.fromMillis(Date.now() + 3600000),
  });
  await db.doc(`users/${expiredTempUser}`).set({
    name: 'منتهي الحظر',
    phone: '+9647801000015',
    isAdmin: false,
    isBlocked: false,
    blockedUntilMs: Date.now() - 3600000,
  });

  const authRecords = new Map([
    [uids.blocked, { uid: uids.blocked, email: 'blocked@aqar.test', disabled: false }],
    [uids.tempBlocked, { uid: uids.tempBlocked, email: 'temp@aqar.test', disabled: false }],
    [uids.suspended, { uid: uids.suspended, email: 'susp@aqar.test', disabled: false }],
    [disabledUser, { uid: disabledUser, email: 'dis@aqar.test', disabled: true }],
    [modSuspUser, { uid: modSuspUser, email: 'mod@aqar.test', disabled: false }],
    [statusReviewUser, { uid: statusReviewUser, email: 'stat@aqar.test', disabled: false }],
    [tempTsUser, { uid: tempTsUser, email: 'tempts@aqar.test', disabled: false }],
    [expiredTempUser, { uid: expiredTempUser, email: 'exp@aqar.test', disabled: false }],
    [uids.activeUser, { uid: uids.activeUser, email: 'act@aqar.test', disabled: false }],
  ]);
  const authAdmin = makeFakeAuth(authRecords);

  // H-2 & MEDIUM-1: ALL restricted variants MUST be denied self-deletion via Backend AND direct Firestore SDK!
  for (const restrictedUid of [
    uids.blocked,
    uids.tempBlocked,
    uids.suspended,
    disabledUser,
    modSuspUser,
    statusReviewUser,
    tempTsUser,
  ]) {
    await assert.rejects(
      deleteUserAccountCore({ actorUid: restrictedUid, targetUid: restrictedUid, firestore: db, authAdmin }),
      e => e.code === 'permission-denied',
    );
    assert.equal(await fsRequest('DELETE', `users/${restrictedUid}`, restrictedUid), 403);
    assert.equal((await db.doc(`users/${restrictedUid}`).get()).exists, true);
  }
  // Blocked user cannot delete via Firestore client rules or create alt account regardless of restriction field
  assert.equal((await db.doc(`phone_login_index/${blockedPhoneHash}`).get()).exists, true);
  for (const restrictedCaller of [uids.blocked, disabledUser, modSuspUser, statusReviewUser, tempTsUser]) {
    await assert.rejects(
      indexExports.createPasswordAccount.run({
        auth: { uid: restrictedCaller },
        data: { name: 'اسم بديل', phone: '07801000099', email: 'alt@aqar.test', password: 'Password123' },
      }),
      e => e.code === 'permission-denied',
    );
  }

  // Missing / empty HMAC key MUST fail closed (not use weak fallback)
  await assert.rejects(
    indexExports._createPasswordAccountCore(
      { data: { name: 'تست مفتاح', phone: '07801000088', email: 'k@aqar.test', password: 'Password123' } },
      { firestore: db, authAdmin, hmacSecret: '', skipRateLimit: true },
    ),
    e => e.code === 'failed-precondition',
  );

  // Firestore Rules block ALL client users/ create, delete, and login index direct tampering (HIGH-1 & HIGH-2)
  assert.equal(
    await fsRequest('POST', `users?documentId=${U('client_bypass')}`, U('client_bypass'), {
      fields: {
        uid: { stringValue: U('client_bypass') },
        isAdmin: { booleanValue: false },
        isBlocked: { booleanValue: false },
        accountType: { stringValue: 'user' },
        accountMode: { stringValue: 'user' },
      },
    }),
    403,
  );
  assert.equal(await fsRequest('DELETE', `users/${uids.activeUser}`, uids.activeUser), 403);
  assert.equal(
    await fsRequest('POST', 'phone_login_index?documentId=fake_idx', uids.activeUser, {
      fields: { uid: { stringValue: uids.activeUser }, authEmail: { stringValue: 'a@aqar.test' } },
    }),
    403,
  );
  assert.equal(
    await fsRequest('POST', 'email_login_index?documentId=fake_eidx', uids.activeUser, {
      fields: { uid: { stringValue: uids.activeUser }, authEmail: { stringValue: 'a@aqar.test' } },
    }),
    403,
  );

  // Expired temporary ban user CAN self-delete cleanly and is NOT restricted
  await assert.doesNotReject(() =>
    deleteUserAccountCore({ actorUid: expiredTempUser, targetUid: expiredTempUser, firestore: db, authAdmin }),
  );
  assert.equal((await db.doc(`users/${expiredTempUser}`).get()).exists, false);

  // Active non-admin user STILL deletes own account cleanly via official backend callable
  const activeRes = await deleteUserAccountCore({
    actorUid: uids.activeUser,
    targetUid: uids.activeUser,
    firestore: db,
    authAdmin,
  });
  assert.equal(activeRes.ok, true);
  assert.equal((await db.doc(`users/${uids.activeUser}`).get()).exists, false);
});

test('H-3, H-4 & Section 9: mandatory evidence in Method B, self-admin blocks, area sync & isolated finance authority', async () => {
  // H-4: Admin cannot promote self or another Admin to representative
  await assert.rejects(
    call('promoteUserToRepresentative', uids.adminA, { userId: uids.adminA, assignedAreas: ['ramadi'] }),
    e => e.code === 'permission-denied',
  );
  await assert.rejects(
    call('promoteUserToRepresentative', uids.adminA, { userId: uids.adminB, assignedAreas: ['ramadi'] }),
    e => e.code === 'permission-denied',
  );

  // Section 9: Promotion syncs representative_areas.assignedRepIds
  const promoted = await call('promoteUserToRepresentative', uids.adminA, {
    userId: uids.repUser,
    assignedAreas: ['ramadi'],
    monthlyTarget: 20,
  });
  assert.equal(promoted.ok, true);
  assert.ok((await db.doc('representative_areas/ramadi').get()).data().assignedRepIds.includes(uids.repUser));

  // Section 9: updateRepresentative area update syncs representative_areas.assignedRepIds
  await call('updateRepresentative', uids.adminA, {
    representativeId: uids.repUser,
    assignedAreas: ['fallujah'],
    reason: 'نقل إلى الفلوجة',
  });
  assert.equal((await db.doc('representative_areas/ramadi').get()).data().assignedRepIds.includes(uids.repUser), false);
  assert.equal((await db.doc('representative_areas/fallujah').get()).data().assignedRepIds.includes(uids.repUser), true);

  // Publish venue & unpublished venue
  const unpubVenue = U('venue_unpub');
  const pubVenue = U('venue_pub');
  await db.doc(`booking_venues/${unpubVenue}`).set({
    ownerId: uids.owner,
    name: 'شاليه غير منشور',
    category: 'chalet',
    verificationStatus: 'pending',
    active: false,
  });
  await db.doc(`booking_venues/${pubVenue}`).set({
    ownerId: uids.owner,
    name: 'قاعة منشورة',
    category: 'hall',
    verificationStatus: 'verified',
    active: true,
  });

  // H-3: Reject manual attribution WITHOUT evidenceSummary or WITHOUT lead/visit proof
  await assert.rejects(
    call('adminVerifyAttribution', uids.adminA, {
      activityType: 'hall',
      activityId: pubVenue,
      decision: 'approve',
      representativeId: uids.repUser,
      reason: 'محاولة اعتماد بلا دليل',
    }),
    e => e.code === 'failed-precondition',
  );
  await assert.rejects(
    call('adminVerifyAttribution', uids.adminA, {
      activityType: 'hall',
      activityId: pubVenue,
      decision: 'approve',
      representativeId: uids.repUser,
      evidenceSummary: 'ملخص طويل بما يكفي لكنه لا يرتبط بأي سجل زيارة أو lead',
      reason: 'لا يوجد سجل فعلي',
    }),
    e => e.code === 'failed-precondition',
  );

  // Seed lead WITHOUT visits -> still rejected!
  const emptyLeadId = U('lead_novisit');
  await db.doc(`representative_leads/${emptyLeadId}`).set({
    leadId: emptyLeadId,
    representativeId: uids.repUser,
    activityType: 'hall',
    visitsCount: 0,
    leadStatus: 'new',
  });
  await assert.rejects(
    call('adminVerifyAttribution', uids.adminA, {
      activityType: 'hall',
      activityId: pubVenue,
      decision: 'approve',
      representativeId: uids.repUser,
      leadId: emptyLeadId,
      evidenceSummary: 'محاولة اعتماد على سجل خالٍ من الزيارات',
      reason: 'اختبار رفض غياب الزيارة',
    }),
    e => e.code === 'failed-precondition',
  );

  // Add meaningful visit -> unpublished venue saves attribution with ZERO commission; published venue issues 1 commission idempotently
  await db.doc(`representative_leads/${emptyLeadId}`).update({
    visitsCount: 1,
    lastVisitResult: 'اتفاق مبدئي مع المالك',
  });
  const unpubVerify = await call('adminVerifyAttribution', uids.adminA, {
    activityType: 'chalet',
    activityId: unpubVenue,
    decision: 'approve',
    representativeId: uids.repUser,
    leadId: emptyLeadId,
    evidenceSummary: 'تأكيد استقطاب لنشاط غير منشور بعد التحقق من الزيارة',
    reason: 'نشاط غير منشور',
  });
  assert.equal(unpubVerify.commissionResult, null);
  assert.equal((await db.doc(`representative_commissions/venue_${unpubVenue}`).get()).exists, false);

  const pubVerify = await call('adminVerifyAttribution', uids.adminA, {
    activityType: 'hall',
    activityId: pubVenue,
    decision: 'approve',
    representativeId: uids.repUser,
    leadId: emptyLeadId,
    evidenceSummary: 'اعتماد إسناد قاعة منشورة مع وجود سجل زيارة ومتابعة موثق',
    reason: 'اعتماد كامل',
  });
  assert.equal(pubVerify.commissionResult.created, true);
  assert.equal(pubVerify.commissionResult.commissionAmount, 10000);

  // Re-running trigger never creates duplicate commission
  const replay = await rf._issueCommissionForPublishedActivity({ activityType: 'hall', activityId: pubVenue });
  assert.equal(replay.created, false);
  assert.equal(replay.reason, 'already_exists');

  // Section 9: Booking reviewer CANNOT review/approve rep commissions or read rep_commissions without canManageRepresentativeFinance
  await assert.rejects(
    call('reviewRepresentativeCommission', uids.bookingFin, {
      commissionId: `venue_${pubVenue}`,
      status: 'Approved',
    }),
    e => e.code === 'permission-denied',
  );
  assert.equal(await fsRequest('GET', `representative_commissions/venue_${pubVenue}`, uids.bookingFin), 403);
  assert.equal(await fsRequest('GET', `representative_commissions/venue_${pubVenue}`, uids.repFin), 200);

  // Rep cannot approve own commission
  await assert.rejects(
    call('reviewRepresentativeCommission', uids.repUser, {
      commissionId: `venue_${pubVenue}`,
      status: 'Approved',
    }),
    e => e.code === 'permission-denied',
  );

  // H-4: Admin cannot resolve dispute if admin is party (`filedByUid` / `targetRepId`)
  const dispId = U('disp_self');
  await db.doc(`representative_disputes/${dispId}`).set({
    disputeId: dispId,
    entityKey: `venue_${pubVenue}`,
    filedByUid: uids.adminA,
    currentRepresentativeId: uids.repUser,
    status: 'open',
  });
  await assert.rejects(
    call('resolveRepresentativeDispute', uids.adminA, {
      disputeId: dispId,
      decision: 'resolved_original',
      reason: 'محاولة حل نزاع شخصي',
    }),
    e => e.code === 'permission-denied',
  );
});

test('G47.2 HMAC Dual-Read, Temp Ban Expiry Preservation, Federated Sign-In & Push State Machine + 30 Visits Check', async () => {
  const secret = process.env.IDENTITY_HASH_HMAC_KEY;
  const legacyBannedPhone = '+9647802220001';
  const hmacBannedPhone = '+9647802220002';
  const tempDeletedUid = U('temp_del_user');
  const tempDeletedPhone = '+9647802220003';
  const futureExpiryMs = Date.now() + 60000;

  // Seed a legacy SHA-256 hash doc only (must continue blocking after HMAC upgrade!)
  await db.doc(`blocked_identity_hashes/${sha256Hex(legacyBannedPhone)}`).set({
    kind: 'phone',
    sourceUid: 'legacy_uid',
    reason: 'deleted_while_restricted',
  });

  // Admin deletes tempDeletedUid while temporarily blocked -> HMAC doc stores isPermanent=false & expiresAtMs
  await db.doc(`users/${tempDeletedUid}`).set({
    name: 'حذف مؤقت',
    phone: tempDeletedPhone,
    phoneNormalized: tempDeletedPhone,
    email: 'tempdel@aqar.test',
    isAdmin: false,
    isBlocked: true,
    blockedUntilMs: futureExpiryMs,
  });
  const fakeAuthMap = new Map([
    [tempDeletedUid, { uid: tempDeletedUid, email: 'tempdel@aqar.test', phoneNumber: tempDeletedPhone, disabled: false }],
    [hmacBannedPhone, { uid: 'new_social', email: 'hmacban@aqar.test', phoneNumber: hmacBannedPhone, disabled: false, metadata: { creationTime: new Date().toISOString() } }],
  ]);
  const fakeAuth = {
    async getUser(uid) {
      if (!fakeAuthMap.has(uid)) { const e = new Error('nf'); e.code = 'auth/user-not-found'; throw e; }
      return fakeAuthMap.get(uid);
    },
    async createUser(props) {
      const uid = U(`created_${Math.random().toString(36).slice(2, 6)}`);
      fakeAuthMap.set(uid, { uid, ...props });
      return { uid, ...props };
    },
    async getUserByEmail(em) {
      for (const rec of fakeAuthMap.values()) if (rec.email === em) return rec;
      const e = new Error('nf'); e.code = 'auth/user-not-found'; throw e;
    },
    async revokeRefreshTokens() {},
    async deleteUser(uid) { fakeAuthMap.delete(uid); },
  };

  await deleteUserAccountCore({
    actorUid: uids.adminA,
    targetUid: tempDeletedUid,
    firestore: db,
    authAdmin: fakeAuth,
  });
  const tempHmacSnap = await db.doc(`blocked_identity_hashes/${hmacDocId(tempDeletedPhone, secret)}`).get();
  assert.equal(tempHmacSnap.exists, true);
  assert.equal(tempHmacSnap.data().hashScheme, 'hmac-sha256');
  assert.equal(tempHmacSnap.data().isPermanent, false);
  assert.equal(tempHmacSnap.data().expiresAtMs, futureExpiryMs);

  // Dual-read blocks BOTH legacy SHA-256 phone AND active temp HMAC phone
  for (const blockedP of [legacyBannedPhone, tempDeletedPhone]) {
    await assert.rejects(
      indexExports._createPasswordAccountCore(
        { data: { name: 'مستخدم جديد', phone: blockedP, email: 'fresh@aqar.test', password: 'Password123' } },
        { firestore: db, authAdmin: fakeAuth, skipRateLimit: true },
      ),
      e => e.code === 'permission-denied',
    );
  }

  // Once temporary block expires (nowMs > futureExpiryMs), re-registration succeeds while audit hash stays in DB
  const unblockedRes = await indexExports._createPasswordAccountCore(
    { data: { name: 'بعد انتهاء الحظر', phone: tempDeletedPhone, email: 'aftertemp@aqar.test', password: 'Password123' } },
    { firestore: db, authAdmin: fakeAuth, nowMs: futureExpiryMs + 5000, skipRateLimit: true },
  );
  assert.ok(unblockedRes.authEmail);
  assert.equal((await db.doc(`blocked_identity_hashes/${hmacDocId(tempDeletedPhone, secret)}`).get()).exists, true);

  // Federated Social/Phone Sign-In rejects blocked HMAC identity & cleans up fresh transient Auth user
  await db.doc(`blocked_identity_hashes/${hmacDocId(hmacBannedPhone, secret)}`).set({
    hashScheme: 'hmac-sha256',
    kind: 'phone',
    isPermanent: true,
    expiresAtMs: null,
  });
  fakeAuthMap.set(U('soc_blocked'), {
    uid: U('soc_blocked'),
    phoneNumber: hmacBannedPhone,
    email: 'socbanned@aqar.test',
    disabled: false,
    providerData: [{ providerId: 'google.com' }],
    metadata: { creationTime: new Date().toISOString() },
  });
  await assert.rejects(
    completeFederatedSignInCore({
      actorUid: U('soc_blocked'),
      tokenClaims: { firebase: { sign_in_provider: 'google.com' } },
      firestore: db,
      authAdmin: fakeAuth,
    }),
    e => e.code === 'permission-denied',
  );
  assert.equal(fakeAuthMap.has(U('soc_blocked')), false, 'Fresh blocked social Auth stub should be removed');

  // Allowed federated sign-in creates users/{uid} & login index cleanly on backend
  const okSocialUid = U('soc_ok');
  fakeAuthMap.set(okSocialUid, {
    uid: okSocialUid,
    displayName: 'مستخدم جوجل',
    phoneNumber: '+9647802220099',
    email: 'googleok@aqar.test',
    disabled: false,
    providerData: [{ providerId: 'google.com' }],
    metadata: { creationTime: new Date().toISOString() },
  });
  const socRes = await completeFederatedSignInCore({
    actorUid: okSocialUid,
    tokenClaims: { firebase: { sign_in_provider: 'google.com' } },
    firestore: db,
    authAdmin: fakeAuth,
  });
  assert.equal(socRes.ok, true);
  assert.equal((await db.doc(`users/${okSocialUid}`).get()).exists, true);
  assert.equal((await db.doc(`phone_login_index/${sha256Hex('+9647802220099')}`).get()).exists, true);

  // MEDIUM-3 Push 120s state separation: crash BEFORE sendFcm ('claimed') retries safely after 120s; crash AFTER sendFcm ('sending') quarantines as 'uncertain_after_dispatch'
  const pushUid = U('push_g472');
  const pushTok = 'fcm-token-g472-00000000000000000001';
  await db.doc(`users/${pushUid}`).set({ name: 'PushUser', fcmToken: pushTok, notificationsEnabled: true, isBlocked: false });

  const preCrashId = U('n_pre_crash');
  await db.doc(`notifications/${preCrashId}`).set({ userId: pushUid, type: 'general', title: 'قبل الإرسال', message: 'اختبار', readBy: [] });
  const preSnap = await db.doc(`notifications/${preCrashId}`).get();
  const preKey = pushInternals.resolvePushEvent(preSnap.data(), null, preCrashId).key;
  const preDocId = cryptoHash(`aqar_fcm:${preKey}:${sha256Hex(pushTok)}`);
  const baseNow = Date.now();
  await db.doc(`push_deliveries/${preDocId}`).set({
    status: 'attempting',
    deliveryStatus: 'attempting',
    phase: 'claimed',
    attemptCount: 1,
    updatedAt: Timestamp.fromMillis(baseNow - 130000),
  });
  let preSent = 0;
  const preRecovery = await pushInternals.processAqarPushEvent(
    { params: { notificationId: preCrashId }, data: { before: { exists: false }, after: preSnap } },
    { db, sendFcm: async () => { preSent++; return 'pre-crash-ok'; }, now: baseNow },
  );
  assert.equal(preSent, 1);
  assert.equal(preRecovery.results[0].deliveryStatus, 'accepted');

  const postCrashId = U('n_post_crash');
  await db.doc(`notifications/${postCrashId}`).set({ userId: pushUid, type: 'general', title: 'بعد الإرسال', message: 'اختبار', readBy: [] });
  const postSnap = await db.doc(`notifications/${postCrashId}`).get();
  const postKey = pushInternals.resolvePushEvent(postSnap.data(), null, postCrashId).key;
  const postDocId = cryptoHash(`aqar_fcm:${postKey}:${sha256Hex(pushTok)}`);
  await db.doc(`push_deliveries/${postDocId}`).set({
    status: 'attempting',
    deliveryStatus: 'attempting',
    phase: 'sending',
    attemptCount: 1,
    updatedAt: Timestamp.fromMillis(baseNow - 130000),
  });
  let postSent = 0;
  const postQuarantine = await pushInternals.processAqarPushEvent(
    { params: { notificationId: postCrashId }, data: { before: { exists: false }, after: postSnap } },
    { db, sendFcm: async () => { postSent++; return 'must-not-resend'; }, now: baseNow },
  );
  assert.equal(postSent, 0, 'Must NOT blindly re-send when previous crash happened in sending phase');
  assert.equal(postQuarantine.results[0].status, 'uncertain_after_dispatch');
  const qDoc = (await db.doc(`push_deliveries/${postDocId}`).get()).data();
  assert.equal(qDoc.deliveryStatus, 'review_required');
  assert.equal(qDoc.phase, 'uncertain_after_dispatch');

  // Section 10: Admin attribution verification reads newest visit even when rep has 30 visits (> 25 limit previously dropped)
  const targetVenue30 = U('venue_30_visits');
  await db.doc(`booking_venues/${targetVenue30}`).set({
    ownerId: uids.owner,
    name: 'منتجع الـ 30 زيارة',
    category: 'chalet',
    verificationStatus: 'verified',
    active: true,
  });
  const baseVisitMs = Date.now() - 100000;
  for (let i = 1; i <= 29; i++) {
    await db.doc(`representative_visits/${U(`v_${String(i).padStart(2, '0')}`)}`).set({
      representativeId: uids.repUser,
      activityId: U(`other_act_${i}`),
      result: `زيارة قديمة رقم ${i}`,
      visitDateMs: baseVisitMs + i * 100,
      createdAtMs: baseVisitMs + i * 100,
    });
  }
  await db.doc(`representative_visits/${U('v_30_newest')}`).set({
    representativeId: uids.repUser,
    activityId: targetVenue30,
    result: 'أحدث زيارة ميدانية رقم 30 للمنتجع',
    visitDateMs: baseVisitMs + 999999,
    createdAtMs: baseVisitMs + 999999,
  });
  const verify30 = await call('adminVerifyAttribution', uids.adminA, {
    activityType: 'chalet',
    activityId: targetVenue30,
    decision: 'approve',
    representativeId: uids.repUser,
    evidenceSummary: 'تم التحقق من أحدث زيارة رقم 30 بنجاح رغم تجاوز 25 زيارة سابقة',
    reason: 'اعتماد الزيارة رقم 30',
  });
  assert.equal(verify30.ok, true);
  assert.equal(verify30.commissionResult.created, true);
});

function cryptoHash(v) {
  return require('node:crypto').createHash('sha256').update(String(v)).digest('hex');
}
