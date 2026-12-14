'use strict';

// FINAL ACCEPTANCE E2E TEST — ALL 4 ACTIVITY TYPES (office, chalet, farm, hall)
// Executes the complete 13-step end-to-end journey on live isolated demo-aqar
// Firestore (127.0.0.1:8185) + Storage (127.0.0.1:9198) Emulators.
const { test, before } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');

if (process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8185' ||
    process.env.FIREBASE_STORAGE_EMULATOR_HOST !== '127.0.0.1:9198' ||
    process.env.GCLOUD_PROJECT !== 'demo-aqar') {
  throw Error('Isolated demo-aqar emulators required');
}
if (!getApps().length) initializeApp({ projectId: 'demo-aqar', storageBucket: 'demo-aqar.appspot.com' });
const db = getFirestore();
const repFns = require('./representative_functions');

const FS_BASE = 'http://127.0.0.1:8185/v1/projects/demo-aqar/databases/(default)/documents';
const ST_BASE = 'http://127.0.0.1:9198/v0/b/demo-aqar.appspot.com/o';

const RUN = Date.now().toString().slice(-6);
const ctx = uid => ({ auth: { uid } });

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

async function fsGet(docPath, uid) {
  const res = await fetch(`${FS_BASE}/${docPath}`, {
    method: 'GET',
    headers: uid ? { Authorization: `Bearer ${emulatorJwt(uid)}` } : {},
  });
  return res.status;
}

async function stUpload(objectPath, uid, contentType = 'image/jpeg') {
  const res = await fetch(`${ST_BASE}?uploadType=media&name=${encodeURIComponent(objectPath)}`, {
    method: 'POST',
    headers: {
      'Content-Type': contentType,
      ...(uid ? { Authorization: `Firebase ${emulatorJwt(uid)}` } : {}),
    },
    body: Buffer.from([255, 216, 255, 217]),
  });
  return res.status;
}

async function stRead(objectPath, uid) {
  const res = await fetch(`${ST_BASE}/${encodeURIComponent(objectPath)}?alt=media`, {
    method: 'GET',
    headers: uid ? { Authorization: `Firebase ${emulatorJwt(uid)}` } : {},
  });
  return res.status;
}

const ADMIN_UID = `e2e_admin_${RUN}`;
const REP_UID = `e2e_rep_${RUN}`;
const NORMAL_UID = `e2e_normal_${RUN}`;
let repCode = '';
let repReferralLink = '';

before(async () => {
  await db.doc('representative_settings/config').set({
    commissionRates: { office: 5000, chalet: 7500, farm: 7500, hall: 10000 },
    rateVersion: 1,
    unverifiedProtectionHours: 48,
    verifiedProtectionDays: 14,
  });
  await db.doc(`users/${ADMIN_UID}`).set({ name: 'مدير القبول', isAdmin: true, isBlocked: false });
  // Step 1: Existing normal user in app
  await db.doc(`users/${REP_UID}`).set({
    name: 'أحمد المندوب',
    phone: '07801112233',
    email: 'rep@aqar.test',
    isAdmin: false,
    isBlocked: false,
    accountType: 'user',
    accountMode: 'user',
  });
  await db.doc(`users/${NORMAL_UID}`).set({
    name: 'مستخدم عادي',
    isAdmin: false,
    isBlocked: false,
    accountType: 'user',
  });
});

test('E2E Steps 1-4: Existing user promoted with same UID, gets rep dashboard + referral link/code, normal user denied', async () => {
  // Normal user cannot read non-existent or rep profile
  assert.equal(await fsGet(`representatives/${REP_UID}`, NORMAL_UID), 403);

  // Step 2: Admin promotes existing user to representative (same UID, no second Auth user)
  const promoted = await repFns.promoteUserToRepresentative.run({
    data: { userId: REP_UID, assignedAreas: [E2E_AREA, 'fallujah'], monthlyTarget: 20 },
    ...ctx(ADMIN_UID),
  });
  assert.equal(promoted.ok, true);
  assert.match(promoted.representativeCode, /^(R-[A-HJ-NP-Z2-9]{4,8}|REP-[A-Z0-9]{6})$/);
  repCode = promoted.representativeCode;
  repReferralLink = promoted.referralLink;

  // Step 3 & 4: Rep reads own profile & referral link/code; normal user still denied
  assert.equal(await fsGet(`representatives/${REP_UID}`, REP_UID), 200);
  assert.equal(await fsGet(`representatives/${REP_UID}`, NORMAL_UID), 403);
  const repProfileDoc = (await db.doc(`representatives/${REP_UID}`).get()).data();
  assert.equal(repProfileDoc.uid, REP_UID);
  repReferralLink = repProfileDoc.referralLink || promoted.referralLink || '';
  assert.ok(repReferralLink.includes(repCode));

  const userDoc = (await db.doc(`users/${REP_UID}`).get()).data();
  assert.equal(userDoc.isRepresentative, true);
  assert.equal(userDoc.representativeStatus, 'active');
  assert.equal(userDoc.representativeCode, repCode);
});

const E2E_AREA = `ramadi_${RUN}`;
const SCENARIOS = [
  { type: 'office', expectedAmount: 5000, phone: `078${RUN}01`, label: 'مكتب القبول العقاري' },
  { type: 'chalet', expectedAmount: 7500, phone: `078${RUN}02`, label: 'شاليه القبول السياحي' },
  { type: 'farm', expectedAmount: 7500, phone: `078${RUN}03`, label: 'مزرعة القبول الزراعية' },
  { type: 'hall', expectedAmount: 10000, phone: `078${RUN}04`, label: 'قاعة القبول للمناسبات' },
];

for (const sc of SCENARIOS) {
  test(`E2E Steps 5-13 [${sc.type.toUpperCase()}]: Lead -> Visit -> Owner Onboard -> Publish -> Single Commission (${sc.expectedAmount} IQD) -> Approve -> Payout + Receipt`, async () => {
    const ownerUid = `e2e_owner_${sc.type}_${RUN}`;
    const activityId = `e2e_${sc.type}_${RUN}`;
    const activityKey = `${sc.type}_${activityId}`;

    // Step 5: Rep creates lead + logs visit + uploads visit proof to Storage
    const leadRes = await repFns.createRepresentativeLead.run({
      data: {
        activityName: `${sc.label} ${RUN}`,
        activityType: sc.type,
        ownerName: `مالك ${sc.type}`,
        phone: sc.phone,
        areaId: E2E_AREA,
        address: `الرمادي حي ${RUN}`,
      },
      ...ctx(REP_UID),
    });
    assert.equal(leadRes.ok, true);
    assert.ok(leadRes.leadId);

    const proofPath = `representative_visit_proofs/${REP_UID}/e2e_${sc.type}_${RUN}.jpg`;
    assert.equal(await stUpload(proofPath, REP_UID, 'image/jpeg'), 200);
    assert.equal(await stRead(proofPath, REP_UID), 200);

    const visitRes = await repFns.addRepresentativeVisit.run({
      data: {
        leadId: leadRes.leadId,
        result: 'مهتم بالتسجيل',
        notes: 'زيارة ميدانية موثقة',
        proofPhotos: [proofPath],
      },
      ...ctx(REP_UID),
    });
    assert.equal(visitRes.ok, true);

    // Step 6: Owner has/creates own account independently
    await db.doc(`users/${ownerUid}`).set({
      name: `مالك ${sc.type}`,
      phone: sc.phone,
      isAdmin: false,
      isBlocked: false,
      accountType: 'user',
    });

    // Step 7: Owner submits onboarding request via existing flow + referral attribution
    if (sc.type === 'office') {
      await db.doc(`officeRequests/${activityId}`).set({
        ownerId: ownerUid,
        name: `${sc.label} ${RUN}`,
        phone: sc.phone,
        status: 'pending',
      });
    } else {
      await db.doc(`booking_venues/${activityId}`).set({
        ownerId: ownerUid,
        name: `${sc.label} ${RUN}`,
        category: sc.type,
        active: false,
        verificationStatus: 'pending',
      });
    }

    // Point #4: ONLY the activity owner can confirm their referral attribution (rep & third-party user MUST be rejected)
    await assert.rejects(
      () => repFns.recordReferralAttribution.run({
        data: { referralCode: repCode, activityType: sc.type, activityId, applicationId: activityId },
        ...ctx(REP_UID),
      }),
      e => e.code === 'permission-denied' || e.code === 'failed-precondition',
    );
    await assert.rejects(
      () => repFns.recordReferralAttribution.run({
        data: { referralCode: repCode, activityType: sc.type, activityId, applicationId: activityId },
        ...ctx(NORMAL_UID),
      }),
      e => e.code === 'permission-denied',
    );

    const attrRes = await repFns.recordReferralAttribution.run({
      data: {
        referralCode: repCode,
        activityType: sc.type,
        activityId,
        applicationId: activityId,
      },
      ...ctx(ownerUid),
    });
    assert.equal(attrRes.ok, true);

    // Step 8: Verify ZERO commission exists BEFORE actual publish (even if issuer runs early)
    const earlyCheck = await repFns._issueCommissionForPublishedActivity({ activityType: sc.type, activityId });
    assert.equal(earlyCheck.created, false);
    const beforeComm = await db.doc(`representative_commissions/${activityKey}`).get();
    assert.equal(beforeComm.exists, false, 'Commission MUST NOT exist before actual publish');

    // Step 9 & 10: Admin approves & publishes -> trigger creates commission ONCE ONLY
    if (sc.type === 'office') {
      await db.doc(`offices/${activityId}`).set({ ownerId: ownerUid, status: 'active', name: `${sc.label} ${RUN}` });
    } else {
      await db.doc(`booking_venues/${activityId}`).set({ ownerId: ownerUid, category: sc.type, active: true, verificationStatus: 'verified', name: `${sc.label} ${RUN}` });
    }
    const issued1 = await repFns._issueCommissionForPublishedActivity({ activityType: sc.type, activityId });
    assert.equal(issued1.created, true);
    assert.equal(issued1.commissionAmount, sc.expectedAmount);
    const commId = issued1.commissionId;
    assert.ok(commId, 'Commission ID must be returned');
    // Replay trigger to prove strict idempotency (zero duplicate commissions)
    const issued2 = await repFns._issueCommissionForPublishedActivity({ activityType: sc.type, activityId });
    assert.equal(issued2.created, false);

    const commDoc = (await db.doc(`representative_commissions/${commId}`).get()).data();
    assert.ok(commDoc, 'Commission MUST be created on publish');
    assert.equal(commDoc.commissionAmount, sc.expectedAmount);
    assert.equal(commDoc.representativeId, REP_UID);
    assert.equal(commDoc.commissionRateVersion, 1);

    // Security: Rep CANNOT self-approve own commission
    await assert.rejects(
      () => repFns.reviewRepresentativeCommission.run({
        data: { commissionId: commId, status: 'Approved', note: 'self' },
        ...ctx(REP_UID),
      }),
      e => e.code === 'permission-denied',
    );

    // Step 11: Admin reviews and approves commission
    const approveRes = await repFns.reviewRepresentativeCommission.run({
      data: { commissionId: commId, status: 'Approved', note: 'مراجعة واعتماد القبول النهائي' },
      ...ctx(ADMIN_UID),
    });
    assert.equal(approveRes.ok, true);
    assert.equal((await db.doc(`representative_commissions/${commId}`).get()).data().status, 'Approved');

    // Security: Rep CANNOT record payout for self
    await assert.rejects(
      () => repFns.recordRepresentativePayout.run({
        data: { representativeId: REP_UID, commissionIds: [commId], paymentReference: 'SELF' },
        ...ctx(REP_UID),
      }),
      e => e.code === 'permission-denied',
    );

    // Step 12: Admin records payout + uploads receipt to Storage
    const payoutRes = await repFns.recordRepresentativePayout.run({
      data: {
        representativeId: REP_UID,
        commissionIds: [commId],
        paymentReference: `ZC-${sc.type.toUpperCase()}-${RUN}`,
        notes: 'صرف عمولة اختبار القبول',
      },
      ...ctx(ADMIN_UID),
    });
    assert.equal(payoutRes.ok, true);
    assert.equal(payoutRes.totalAmount, sc.expectedAmount);

    const receiptPath = `representative_payout_receipts/${payoutRes.payoutId}/receipt_${RUN}.jpg`;
    assert.equal(await stUpload(receiptPath, ADMIN_UID, 'image/jpeg'), 200);
    assert.equal(await stRead(receiptPath, ADMIN_UID), 200);
    assert.equal(await stRead(receiptPath, REP_UID), 200);
    assert.equal(await stRead(receiptPath, NORMAL_UID), 403);

    // Step 13: Verify results visible in BOTH Rep dashboard & Admin dashboard + notifications
    assert.equal(await fsGet(`representative_commissions/${commId}`, REP_UID), 200);
    assert.equal(await fsGet(`representative_commissions/${commId}`, ADMIN_UID), 200);
    assert.equal(await fsGet(`representative_payouts/${payoutRes.payoutId}`, REP_UID), 200);
    assert.equal(await fsGet(`representative_payouts/${payoutRes.payoutId}`, ADMIN_UID), 200);

    const finalComm = (await db.doc(`representative_commissions/${commId}`).get()).data();
    assert.equal(finalComm.status, 'Paid');
    assert.equal(finalComm.payoutId, payoutRes.payoutId);
  });
}

test('E2E Final Totals Check: Paid commissions across all 4 activity types equal 30,000 IQD and notifications delivered', async () => {
  const paidSnap = await db.collection('representative_commissions')
    .where('representativeId', '==', REP_UID)
    .where('status', '==', 'Paid')
    .get();
  assert.equal(paidSnap.size, 4);
  const sum = paidSnap.docs.reduce((acc, d) => acc + (d.data().commissionAmount || 0), 0);
  assert.equal(sum, 30000);
  const notifs = await db.collection('notifications').where('userId', '==', REP_UID).get();
  assert.ok(notifs.size >= 5, `Expected notifications in existing app collection, got ${notifs.size}`);

  // Point #8: Verify sensitive operations are recorded in immutable representative_audit_logs
  const auditSnap = await db.collection('representative_audit_logs').where('actorUid', '==', ADMIN_UID).get();
  assert.ok(auditSnap.size >= 9, `Expected audit log entries for promote + 4 approvals + 4 payouts, got ${auditSnap.size}`);
});
