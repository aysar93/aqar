'use strict';

// Real Firestore & Storage Security Rules tests executed directly against the
// live isolated demo-aqar Firebase Emulators (Firestore 127.0.0.1:8185, Storage 127.0.0.1:9198)
// using unsigned emulator JWTs — zero external client SDK dependencies required.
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
const adminDb = getFirestore();

const FS_BASE = 'http://127.0.0.1:8185/v1/projects/demo-aqar/databases/(default)/documents';
const ST_BASE = 'http://127.0.0.1:9198/v0/b/demo-aqar.appspot.com/o';

function emulatorJwt(uid) {
  const b64u = obj => Buffer.from(JSON.stringify(obj)).toString('base64url');
  const header = b64u({ alg: 'none', typ: 'JWT' });
  const now = Math.floor(Date.now() / 1000);
  const payload = b64u({
    iss: 'https://securetoken.google.com/demo-aqar',
    aud: 'demo-aqar',
    auth_time: now,
    user_id: uid,
    sub: uid,
    iat: now,
    exp: now + 3600,
    firebase: { sign_in_provider: 'password' },
  });
  return `${header}.${payload}.`;
}

async function fsGet(docPath, uid) {
  const headers = uid ? { Authorization: `Bearer ${emulatorJwt(uid)}` } : {};
  const res = await fetch(`${FS_BASE}/${docPath}`, { method: 'GET', headers });
  return res.status;
}

async function fsPatch(docPath, uid, fields) {
  const headers = {
    'Content-Type': 'application/json',
    ...(uid ? { Authorization: `Bearer ${emulatorJwt(uid)}` } : {}),
  };
  const mask = Object.keys(fields).map(k => `updateMask.fieldPaths=${encodeURIComponent(k)}`).join('&');
  const res = await fetch(`${FS_BASE}/${docPath}?${mask}`, {
    method: 'PATCH',
    headers,
    body: JSON.stringify({ fields }),
  });
  return res.status;
}

async function stUpload(objectPath, uid, contentType = 'image/jpeg') {
  // Firebase Storage client API (v0 media upload) enforces storage.rules strictly
  const headers = {
    'Content-Type': contentType,
    ...(uid ? { Authorization: `Firebase ${emulatorJwt(uid)}` } : {}),
  };
  const res = await fetch(`${ST_BASE}?uploadType=media&name=${encodeURIComponent(objectPath)}`, {
    method: 'POST',
    headers,
    body: Buffer.from([255, 216, 255, 217]),
  });
  return res.status;
}

async function stRead(objectPath, uid) {
  const headers = uid ? { Authorization: `Firebase ${emulatorJwt(uid)}` } : {};
  const res = await fetch(`${ST_BASE}/${encodeURIComponent(objectPath)}?alt=media`, {
    method: 'GET',
    headers,
  });
  return res.status;
}

before(async () => {
  await adminDb.doc('users/r_admin').set({ name: 'Admin', isAdmin: true, isBlocked: false });
  await adminDb.doc('users/r_finance').set({ name: 'Finance', isAdmin: false, isBlocked: false, canManageRepresentativeFinance: true });
  await adminDb.doc('users/r_rep1').set({ name: 'Rep 1', isAdmin: false, isBlocked: false, isRepresentative: true, representativeStatus: 'active', representativeCode: 'REP-111111' });
  await adminDb.doc('users/r_rep2').set({ name: 'Rep 2', isAdmin: false, isBlocked: false, isRepresentative: true, representativeStatus: 'active', representativeCode: 'REP-222222' });
  await adminDb.doc('users/r_susp').set({ name: 'Suspended Rep', isAdmin: false, isBlocked: false, isRepresentative: true, representativeStatus: 'suspended', representativeCode: 'REP-333333' });
  await adminDb.doc('users/r_user').set({ name: 'Normal User', isAdmin: false, isBlocked: false, accountType: 'user', accountMode: 'user' });
  await adminDb.doc('users/r_owner').set({ name: 'Owner', isAdmin: false, isBlocked: false });

  await adminDb.doc('representatives/r_rep1').set({ uid: 'r_rep1', status: 'active', representativeCode: 'REP-111111' });
  await adminDb.doc('representatives/r_rep2').set({ uid: 'r_rep2', status: 'active', representativeCode: 'REP-222222' });
  await adminDb.doc('representative_leads/lead_r1').set({ leadId: 'lead_r1', representativeId: 'r_rep1', activityName: 'مكتب 1' });
  await adminDb.doc('representative_visits/visit_r1').set({ visitId: 'visit_r1', representativeId: 'r_rep1', leadId: 'lead_r1' });
  await adminDb.doc('representative_referrals/office_o1').set({ referralId: 'office_o1', representativeId: 'r_rep1', ownerUid: 'r_owner' });
  await adminDb.doc('representative_attributions/office_o1').set({ attributionId: 'office_o1', representativeId: 'r_rep1', ownerUid: 'r_owner' });
  await adminDb.doc('representative_commissions/office_o1').set({ commissionId: 'office_o1', representativeId: 'r_rep1', commissionAmount: 5000, status: 'Eligible' });
  await adminDb.doc('representative_payouts/pay_r1').set({ payoutId: 'pay_r1', representativeId: 'r_rep1', totalAmount: 5000 });
  await adminDb.doc('representative_targets/r_rep1_2026-12').set({ targetId: 'r_rep1_2026-12', representativeId: 'r_rep1', monthlyTarget: 30 });
  await adminDb.doc('representative_areas/ramadi').set({ areaId: 'ramadi', nameAr: 'الرمادي', active: true });
  await adminDb.doc('representative_settings/config').set({ rateVersion: 1, currency: 'IQD' });
  await adminDb.doc('representative_audit_logs/log_1').set({ auditId: 'log_1', actorUid: 'r_admin', action: 'rep_promoted' });
  await adminDb.doc('representative_disputes/disp_1').set({ disputeId: 'disp_1', filedByUid: 'r_rep2', currentRepresentativeId: 'r_rep1', ownerUid: 'r_owner' });
  await adminDb.doc('bookings/bk_private').set({ customerId: 'r_user', ownerId: 'r_owner', status: 'confirmed' });
  await adminDb.doc('offices/office_o1').set({ ownerId: 'r_owner', name: 'مكتب المالك', status: 'active' });
  await adminDb.doc('officeRequests/office_req_o1').set({ ownerId: 'r_owner', name: 'طلب مكتب المالك', status: 'pending' });
  await adminDb.doc('booking_venues/venue_o1').set({ ownerId: 'r_owner', name: 'شاليه المالك', category: 'chalet', active: true });
  await adminDb.doc('properties/prop_o1').set({ ownerId: 'r_owner', userId: 'r_owner', title: 'عقار المالك' });
});

test('Firestore Rules: unauthenticated & regular users cannot self-promote or read rep collections', async () => {
  assert.equal(await fsGet('representatives/r_rep1', null), 403);
  assert.equal(await fsGet('representatives/r_rep1', 'r_user'), 403);
  assert.equal(await fsGet('representative_leads/lead_r1', 'r_user'), 403);
  assert.equal(await fsGet('representative_commissions/office_o1', 'r_user'), 403);
  assert.equal(await fsGet('representative_areas/ramadi', 'r_user'), 403);
  assert.equal(await fsGet('representative_audit_logs/log_1', 'r_user'), 403);

  // Self-promotion via users/{uid} update MUST be denied (403)
  assert.equal(await fsPatch('users/r_user', 'r_user', { isRepresentative: { booleanValue: true } }), 403);
  assert.equal(await fsPatch('users/r_user', 'r_user', { canManageRepresentativeFinance: { booleanValue: true } }), 403);
});

test('Firestore Rules: rep reads ONLY own data, NEVER other rep or audit logs, and CANNOT write directly', async () => {
  // Rep1 reads own data -> 200
  for (const p of [
    'representatives/r_rep1',
    'representative_leads/lead_r1',
    'representative_visits/visit_r1',
    'representative_referrals/office_o1',
    'representative_attributions/office_o1',
    'representative_commissions/office_o1',
    'representative_payouts/pay_r1',
    'representative_targets/r_rep1_2026-12',
    'representative_areas/ramadi',
    'representative_settings/config',
  ]) {
    assert.equal(await fsGet(p, 'r_rep1'), 200, `Expected 200 for rep1 on ${p}`);
  }

  // Rep2 CANNOT read Rep1's data -> 403
  for (const p of [
    'representatives/r_rep1',
    'representative_leads/lead_r1',
    'representative_visits/visit_r1',
    'representative_commissions/office_o1',
    'representative_payouts/pay_r1',
    'representative_targets/r_rep1_2026-12',
  ]) {
    assert.equal(await fsGet(p, 'r_rep2'), 403, `Expected 403 for rep2 on ${p}`);
  }

  // Audit logs denied for rep1
  assert.equal(await fsGet('representative_audit_logs/log_1', 'r_rep1'), 403);

  // Suspended rep denied active-rep-only config & areas
  assert.equal(await fsGet('representative_areas/ramadi', 'r_susp'), 403);
  assert.equal(await fsGet('representative_settings/config', 'r_susp'), 403);

  // Direct client writes to ALL server-authoritative collections MUST be denied (403)
  assert.equal(await fsPatch('representative_commissions/office_o1', 'r_rep1', { commissionAmount: { integerValue: '999999' }, status: { stringValue: 'Paid' } }), 403);
  assert.equal(await fsPatch('representative_leads/lead_r1', 'r_rep1', { leadStatus: { stringValue: 'published' } }), 403);
  assert.equal(await fsPatch('representative_attributions/office_o1', 'r_rep1', { representativeId: { stringValue: 'r_rep2' } }), 403);

  // Point #3: Rep CANNOT modify owner's office, officeRequest, booking_venue, or property on behalf of owner (403)
  assert.equal(await fsPatch('offices/office_o1', 'r_rep1', { name: { stringValue: 'تعديل من مندوب' } }), 403);
  assert.equal(await fsPatch('officeRequests/office_req_o1', 'r_rep1', { status: { stringValue: 'approved' } }), 403);
  assert.equal(await fsPatch('booking_venues/venue_o1', 'r_rep1', { name: { stringValue: 'تعديل شاليه من مندوب' } }), 403);
  assert.equal(await fsPatch('properties/prop_o1', 'r_rep1', { title: { stringValue: 'تعديل عقار من مندوب' } }), 403);
});

test('Firestore Rules: Admin, Finance Admin & Owner read scopes enforced while writes stay server-only', async () => {
  assert.equal(await fsGet('representatives/r_rep1', 'r_admin'), 200);
  assert.equal(await fsGet('representative_audit_logs/log_1', 'r_admin'), 200);
  assert.equal(await fsGet('representative_commissions/office_o1', 'r_admin'), 200);
  assert.equal(await fsPatch('representative_commissions/office_o1', 'r_admin', { status: { stringValue: 'Paid' } }), 403);

  assert.equal(await fsGet('representative_commissions/office_o1', 'r_finance'), 200);
  assert.equal(await fsGet('representative_payouts/pay_r1', 'r_finance'), 200);
  assert.equal(await fsGet('representative_audit_logs/log_1', 'r_finance'), 403);

  assert.equal(await fsGet('representative_referrals/office_o1', 'r_owner'), 200);
  assert.equal(await fsGet('representative_disputes/disp_1', 'r_owner'), 200);
  assert.equal(await fsGet('representative_leads/lead_r1', 'r_owner'), 403);
});

test('Storage Rules: rep uploads own visit proof, cannot access other rep proofs or private owner receipts', async () => {
  const proofPath = `representative_visit_proofs/r_rep1/visit_${Date.now()}.jpg`;
  const hijackPath = `representative_visit_proofs/r_rep1/hijack_${Date.now()}.jpg`;
  const payoutPath = `representative_payout_receipts/pay_r1/rec_${Date.now()}.jpg`;

  // Rep1 uploads & reads own visit proof -> 200
  assert.equal(await stUpload(proofPath, 'r_rep1'), 200);
  assert.equal(await stRead(proofPath, 'r_rep1'), 200);

  // Disallowed MIME / extension & suspended rep -> 403
  assert.equal(await stUpload(`representative_visit_proofs/r_rep1/bad_${Date.now()}.jpg`, 'r_rep1', 'text/plain'), 403);
  assert.equal(await stUpload(`representative_visit_proofs/r_rep1/bad_${Date.now()}.exe`, 'r_rep1', 'image/jpeg'), 403);
  assert.equal(await stUpload(`representative_visit_proofs/r_susp/visit_${Date.now()}.jpg`, 'r_susp', 'image/jpeg'), 403);

  // Rep2 CANNOT upload to Rep1 folder or read Rep1 proof -> 403
  assert.equal(await stUpload(hijackPath, 'r_rep2'), 403);
  assert.equal(await stRead(proofPath, 'r_rep2'), 403);

  // Rep1 CANNOT read private booking receipt -> 403
  assert.equal(await stRead('booking_receipts/bk_private/r_user/123.jpg', 'r_rep1'), 403);

  // Admin uploads payout receipt -> Admin & Rep1 read (200), Rep2 denied (403)
  assert.equal(await stUpload(payoutPath, 'r_admin'), 200);
  assert.equal(await stRead(payoutPath, 'r_admin'), 200);
  assert.equal(await stRead(payoutPath, 'r_rep1'), 200);
  assert.equal(await stRead(payoutPath, 'r_rep2'), 403);
});

test('G23-B Firestore Rules: client cannot write rejection/review fields directly on representative_applications', async () => {
  await adminDb.doc('representative_applications/r_user').set({
    uid: 'r_user',
    fullName: 'متقدم اختبار القواعد',
    phone: '07801119999',
    city: 'الرمادي',
    status: 'pending',
  });

  // Applicant cannot write rejectionReason or reviewedByUid directly
  assert.equal(
    await fsPatch('representative_applications/r_user', 'r_user', {
      status: { stringValue: 'approved' },
    }),
    403,
  );
  assert.equal(
    await fsPatch('representative_applications/r_user', 'r_user', {
      rejectionReason: { stringValue: 'تزوير' },
    }),
    403,
  );

  // Even Admin CANNOT reject or write rejectionReason / reviewedByUid directly from client SDK (must use Cloud Function)
  assert.equal(
    await fsPatch('representative_applications/r_user', 'r_admin', {
      status: { stringValue: 'rejected' },
      rejectionReason: { stringValue: 'رفض مباشر مرفوض بالقواعد' },
    }),
    403,
  );
  assert.equal(
    await fsPatch('representative_applications/r_user', 'r_admin', {
      status: { stringValue: 'approved' },
      reviewedByUid: { stringValue: 'r_admin' },
    }),
    403,
  );
  // Also Admin cannot approve in rules unless representatives/{uid} already exists
  assert.equal(
    await fsPatch('representative_applications/r_user', 'r_admin', {
      status: { stringValue: 'approved' },
    }),
    403,
  );
});
