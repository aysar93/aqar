'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const {
  _rpSaveProjectCore,
  _rpAssignProjectRoleCore,
  _rpManageVerificationCore,
} = require('./residential_projects_functions');

const PROJECT_ID = process.env.GCLOUD_PROJECT || 'demo-g163-verification';
if (!getApps().length) {
  initializeApp({ projectId: PROJECT_ID });
}
const db = getFirestore();

function callReq(uid, data) {
  return { auth: uid ? { uid } : null, data };
}

test('G163: Admin Direct Verification, Owner Flow Preservation & 12-Case Role Security Matrix', async () => {
  const tag = Math.random().toString(36).slice(2, 7);
  const adminUid = `g163_admin_${tag}`;
  const ownerUid = `g163_owner_${tag}`;
  const otherOwnerUid = `g163_other_${tag}`;
  const supervisorUid = `g163_sup_${tag}`;
  const customerUid = `g163_cust_${tag}`;

  await Promise.all([
    db.collection('users').doc(adminUid).set({ name: 'مدير رئيسي G163', isAdmin: true, isBlocked: false }),
    db.collection('users').doc(ownerUid).set({ name: 'مالك المجمع G163', isAdmin: false, isBlocked: false }),
    db.collection('users').doc(otherOwnerUid).set({ name: 'مالك آخر G163', isAdmin: false, isBlocked: false }),
    db.collection('users').doc(supervisorUid).set({ name: 'مشرف المجمع G163', isAdmin: false, isBlocked: false }),
    db.collection('users').doc(customerUid).set({ name: 'عميل G163', isAdmin: false, isBlocked: false }),
  ]);

  // Create Complex A (NO prior owner verification request) & Complex B (Owner request flow)
  const projA = await _rpSaveProjectCore(callReq(adminUid, {
    name: 'مجمع توثيق مباشر G163',
    city: 'الرمادي',
    area: 'التأميم',
    status: 'published',
    isVisible: true,
    managedByPlatformOnly: false,
  }), { firestore: db });

  const projB = await _rpSaveProjectCore(callReq(adminUid, {
    name: 'مجمع طلب مالك G163',
    city: 'الفلوجة',
    area: 'المركز',
    status: 'published',
    isVisible: true,
    managedByPlatformOnly: false,
  }), { firestore: db });

  await _rpAssignProjectRoleCore(callReq(adminUid, { targetUid: ownerUid, role: 'owner', projectIds: [projA.projectId, projB.projectId] }), { firestore: db });
  await _rpAssignProjectRoleCore(callReq(adminUid, { targetUid: supervisorUid, role: 'manager', projectIds: [projA.projectId] }), { firestore: db });

  // Case 9: Badge MUST NOT appear before approval
  const preSnapA = await db.collection('rp_projects').doc(projA.projectId).get();
  assert.equal(preSnapA.data().isVerified === true, false, 'Badge must NOT appear before approval');

  // Case 6, 7, 8: Owner, Supervisor, Customer CANNOT approve/mutate verification
  await assert.rejects(
    () => _rpManageVerificationCore(callReq(ownerUid, { action: 'approve', projectId: projA.projectId, directAdmin: true }), { firestore: db }),
    /محصورة بالمدير الرئيسي/
  );
  await assert.rejects(
    () => _rpManageVerificationCore(callReq(supervisorUid, { action: 'approve', projectId: projA.projectId, directAdmin: true }), { firestore: db }),
    /محصورة بالمدير الرئيسي/
  );
  await assert.rejects(
    () => _rpManageVerificationCore(callReq(customerUid, { action: 'approve', projectId: projA.projectId, directAdmin: true }), { firestore: db }),
    /محصورة بالمدير الرئيسي/
  );

  // Case 1 & 10 & 11: Complex A has NO prior owner request -> Admin directly verifies!
  const directRes = await _rpManageVerificationCore(callReq(adminUid, {
    action: 'approve',
    projectId: projA.projectId,
    directAdmin: true,
    note: 'تم التحقق الميداني المباشر من الإدارة',
  }), { firestore: db });

  assert.equal(directRes.status, 'verified');
  assert.equal(directRes.isVerified, true);
  assert.equal(directRes.verificationSource, 'admin_direct');
  assert.equal(directRes.reviewedByAdminUid, adminUid);
  assert.equal(directRes.reviewedByAdminName, 'مدير رئيسي G163');

  const postProjA = (await db.collection('rp_projects').doc(projA.projectId).get()).data();
  assert.equal(postProjA.isVerified, true);
  assert.equal(postProjA.verificationStatus, 'verified');
  assert.equal(postProjA.verificationSource, 'admin_direct');
  assert.equal(postProjA.verificationReviewedByName, 'مدير رئيسي G163');

  const verDocA = (await db.collection('rp_verifications').doc(projA.projectId).get()).data();
  assert.equal(verDocA.verificationSource, 'admin_direct');
  assert.equal(verDocA.history.length, 1);
  assert.equal(verDocA.history[0].source, 'admin_direct');
  assert.equal(verDocA.history[0].actorUid, adminUid);

  // Verify audit log written
  const audits = await db.collection('rp_audit_logs').where('projectId', '==', projA.projectId).where('action', '==', 'rp_verification_approve').get();
  assert.ok(audits.size >= 1, 'Audit log entry must exist for direct admin verification');
  assert.equal(audits.docs[0].data().details.verificationSource, 'admin_direct');

  // Case 5: Admin suspends verified complex -> badge removed
  const suspRes = await _rpManageVerificationCore(callReq(adminUid, {
    action: 'suspend',
    projectId: projA.projectId,
    note: 'تعليق مؤقت لمراجعة رخصة البناء',
  }), { firestore: db });
  assert.equal(suspRes.status, 'suspended');
  assert.equal(suspRes.isVerified, false);
  const afterSuspA = (await db.collection('rp_projects').doc(projA.projectId).get()).data();
  assert.equal(afterSuspA.isVerified, false);

  // Case 2 & 3 & 4: Owner flow preserved (submit -> needs_documents -> resubmit -> reject -> resubmit -> approve)
  await _rpManageVerificationCore(callReq(ownerUid, {
    action: 'submit',
    projectId: projB.projectId,
    documents: [{
      docType: 'land_deed',
      fileName: 'deed.jpg',
      storagePath: `rp_verifications/${projB.projectId}/${ownerUid}/deed.jpg`,
    }],
    note: 'مرفق سند الأرض',
  }), { firestore: db });

  // Badge still false while under_review
  assert.equal((await db.collection('rp_projects').doc(projB.projectId).get()).data().isVerified, false);

  // Case 3: Request additional docs
  const reqDocs = await _rpManageVerificationCore(callReq(adminUid, {
    action: 'request_documents',
    projectId: projB.projectId,
    note: 'يرجى إرفاق إجازة البناء',
  }), { firestore: db });
  assert.equal(reqDocs.status, 'needs_documents');
  assert.equal(reqDocs.verificationSource, 'owner_request');

  // Case 4: Reject with reason
  const rejRes = await _rpManageVerificationCore(callReq(adminUid, {
    action: 'reject',
    projectId: projB.projectId,
    note: 'مستند غير واضح',
  }), { firestore: db });
  assert.equal(rejRes.status, 'rejected');
  assert.equal(rejRes.isVerified, false);

  // Case 2: Approve owner request -> preserves verificationSource === 'owner_request'
  const appOwner = await _rpManageVerificationCore(callReq(adminUid, {
    action: 'approve',
    projectId: projB.projectId,
    note: 'مستندات مكتملة ومعتمدة',
  }), { firestore: db });
  assert.equal(appOwner.status, 'verified');
  assert.equal(appOwner.isVerified, true);
  assert.equal(appOwner.verificationSource, 'owner_request');

  // Case 12: Unauthorized other owner CANNOT read projB verification documents
  await assert.rejects(
    () => _rpManageVerificationCore(callReq(otherOwnerUid, { action: 'get', projectId: projB.projectId }), { firestore: db }),
    /غير مصرح|محصور|مالك/
  );
});
