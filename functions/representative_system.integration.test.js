'use strict';

// End-to-End Integration & Security Tests for the Representatives Management System
// Runs strictly against isolated demo-aqar Firestore Emulator (127.0.0.1:8185).
const { test, before } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');

if (process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8185' || process.env.GCLOUD_PROJECT !== 'demo-aqar') {
  throw Error('Isolated demo-aqar Firestore emulator required');
}
if (!getApps().length) initializeApp({ projectId: 'demo-aqar' });

const db = getFirestore();
const rf = require('./representative_functions');
const call = (name, uid, data) => rf[name].run({ auth: { uid }, data });

const RUN = `${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`;
const U = k => `rs_${RUN}_${k}`;
const uids = {
  admin: U('admin'),
  finance: U('finance'),
  rep1: U('rep1'),
  rep2: U('rep2'),
  owner1: U('owner1'),
  owner2: U('owner2'),
  regular: U('regular'),
};

let rep1Code = '';
let rep2Code = '';

before(async () => {
  const base = { phone: '07801234567', isBlocked: false };
  await db.doc(`users/${uids.admin}`).set({ ...base, name: 'المدير العام', isAdmin: true });
  await db.doc(`users/${uids.finance}`).set({ ...base, name: 'المدير المالي', isAdmin: false, canManageRepresentativeFinance: true });
  await db.doc(`users/${uids.rep1}`).set({ ...base, name: 'مندوب الرمادي', isAdmin: false });
  await db.doc(`users/${uids.rep2}`).set({ ...base, name: 'مندوب الفلوجة', isAdmin: false });
  await db.doc(`users/${uids.owner1}`).set({ ...base, name: 'صاحب نشاط 1', phone: '07809998877', isAdmin: false });
  await db.doc(`users/${uids.owner2}`).set({ ...base, name: 'صاحب نشاط 2', phone: '07705554433', isAdmin: false });
  await db.doc(`users/${uids.regular}`).set({ ...base, name: 'مستخدم عادي', isAdmin: false });
  // Ensure clean default tariff v1 for deterministic versioning test
  await db.doc('representative_settings/config').set({
    currency: 'IQD',
    rateVersion: 1,
    commissionRates: { office: 5000, chalet: 7500, farm: 7500, hall: 10000 },
    defaultMonthlyTarget: 30,
    unverifiedLeadProtectionHours: 48,
    verifiedLeadProtectionDays: 14,
    staleFollowUpDays: 7,
    maxLeadsPerHour: 20,
  });
});

test('1. Auth & Roles: promote existing user with same UID, block unauthorized, suspend/reactivate/terminate preserving records', async () => {
  // Regular user cannot promote
  await assert.rejects(
    call('promoteUserToRepresentative', uids.regular, { userId: uids.rep1, assignedAreas: ['ramadi'] }),
    e => e.code === 'permission-denied',
  );

  // Admin promotes rep1 & rep2 using existing Firebase UIDs
  const r1 = await call('promoteUserToRepresentative', uids.admin, {
    userId: uids.rep1,
    assignedAreas: ['ramadi'],
    monthlyTarget: 30,
  });
  assert.equal(r1.ok, true);
  assert.equal(r1.uid, uids.rep1);
  assert.match(r1.representativeCode, /^(R-[A-HJ-NP-Z2-9]{4,8}|REP-[A-Z0-9]{6})$/);
  rep1Code = r1.representativeCode;

  const r2 = await call('promoteUserToRepresentative', uids.admin, {
    userId: uids.rep2,
    assignedAreas: ['fallujah'],
    monthlyTarget: 30,
  });
  rep2Code = r2.representativeCode;
  assert.notEqual(rep1Code, rep2Code);

  const user1Doc = (await db.doc(`users/${uids.rep1}`).get()).data();
  assert.equal(user1Doc.isRepresentative, true);
  assert.equal(user1Doc.isAdmin, false); // Rep does NOT get admin privileges
  assert.equal(user1Doc.representativeCode, rep1Code);

  // Suspend rep2 -> cannot create leads while suspended, records preserved
  await call('updateRepresentative', uids.admin, {
    representativeId: uids.rep2,
    status: 'suspended',
    reason: 'إيقاف تجريبي',
  });
  await assert.rejects(
    call('createRepresentativeLead', uids.rep2, {
      activityName: 'مكتب تجريبي',
      activityType: 'office',
      ownerName: 'أحمد',
      phone: '07801112233',
      areaId: 'fallujah',
      address: 'الفلوجة',
    }),
    e => e.code === 'permission-denied',
  );

  // Reactivate rep2
  await call('updateRepresentative', uids.admin, {
    representativeId: uids.rep2,
    status: 'active',
    reason: 'إعادة تفعيل',
  });
  assert.equal((await db.doc(`representatives/${uids.rep2}`).get()).data().status, 'active');
});

test('2. Lead Management, Offline Idempotency & Multi-Factor Duplicate Detection (non-leaking + multi-activity owner)', async () => {
  const chaletName = `شاليه الأنبار الملكي ${RUN}`;
  const farmName = `مزرعة الفرات الخضراء ${RUN}`;
  const lead1 = await call('createRepresentativeLead', uids.rep1, {
    activityName: chaletName,
    activityType: 'chalet',
    ownerName: 'صاحب نشاط 1',
    phone: '07809998877',
    areaId: 'ramadi',
    address: 'الرمادي حي المعلمين',
    visitNotes: 'ملاحظة سرية خاصة بالمندوب الأول',
    clientDraftId: `offline_draft_${RUN}`,
  });
  assert.equal(lead1.ok, true);

  // Offline replay with same clientDraftId is idempotent (no duplicate created)
  const replay = await call('createRepresentativeLead', uids.rep1, {
    activityName: chaletName,
    activityType: 'chalet',
    ownerName: 'صاحب نشاط 1',
    phone: '07809998877',
    areaId: 'ramadi',
    address: 'الرمادي حي المعلمين',
    clientDraftId: `offline_draft_${RUN}`,
  });
  assert.equal(replay.leadId, lead1.leadId);
  assert.equal(replay.idempotentReplay, true);

  // 2nd rep tries registering the SAME chalet -> blocked WITHOUT leaking rep1's identity, phone, or notes!
  await assert.rejects(
    call('createRepresentativeLead', uids.rep2, {
      activityName: chaletName,
      activityType: 'chalet',
      ownerName: 'صاحب نشاط 1',
      phone: '+9647809998877',
      areaId: 'ramadi',
      address: 'الرمادي حي المعلمين',
    }),
    e => {
      assert.equal(e.code, 'already-exists');
      assert.doesNotMatch(e.message, /مندوب الرمادي|07809998877|سرية/);
      return true;
    },
  );

  // SAME owner owns a SECOND distinct activity (farm) -> MUST BE ALLOWED!
  const farmLead = await call('createRepresentativeLead', uids.rep1, {
    activityName: farmName,
    activityType: 'farm',
    ownerName: 'صاحب نشاط 1',
    phone: '07809998877',
    areaId: 'ramadi',
    address: 'الرمادي طريق الحوز',
  });
  assert.equal(farmLead.ok, true);

  // Rep1 cannot set leadStatus to 'published' or edit rep2's leads
  await assert.rejects(
    call('updateRepresentativeLead', uids.rep1, { leadId: lead1.leadId, leadStatus: 'published' }),
    e => e.code === 'permission-denied',
  );
  await assert.rejects(
    call('updateRepresentativeLead', uids.rep2, { leadId: lead1.leadId, visitNotes: 'تطفل' }),
    e => e.code === 'permission-denied',
  );
});

test('3. Referral Method A, Anti-Self-Referral, Published-Only Commission Engine, Idempotency & Tariff Versioning', async () => {
  // Resolve referral code
  const resolved = await call('resolveReferralCode', uids.owner1, { referralCode: rep1Code, trackClick: true });
  assert.equal(resolved.valid, true);
  assert.equal(resolved.referralCode, rep1Code);

  // 3A: Real Estate Office (5,000 IQD)
  const officeId = U('office_1');
  await db.doc(`officeRequests/${officeId}`).set({
    ownerId: uids.owner1,
    userId: uids.owner1,
    name: 'مكتب الأندلس للعقارات',
    status: 'pending',
  });

  // Self-referral by rep1 on own office request MUST fail
  const selfOfficeId = U('self_office');
  await db.doc(`officeRequests/${selfOfficeId}`).set({ ownerId: uids.rep1, userId: uids.rep1, name: 'مكتبي', status: 'pending' });
  await assert.rejects(
    call('recordReferralAttribution', uids.rep1, {
      referralCode: rep1Code,
      activityType: 'office',
      activityId: selfOfficeId,
      referralSource: 'deep_link',
    }),
    e => e.code === 'permission-denied',
  );

  // Owner1 attaches rep1's referral code
  await call('recordReferralAttribution', uids.owner1, {
    referralCode: rep1Code,
    activityType: 'office',
    activityId: officeId,
    referralSource: 'deep_link',
  });

  // Office approved in request ONLY, NOT published yet -> ZERO commission!
  const beforePub = await rf._issueCommissionForPublishedActivity({ activityType: 'office', activityId: officeId });
  assert.equal(beforePub.created, false);
  assert.equal((await db.doc(`representative_commissions/office_${officeId}`).get()).exists, false);

  // Publish office (`offices/{id}` with `status: 'active'`) -> Commission 5,000 IQD created!
  await db.doc(`offices/${officeId}`).set({
    ownerId: uids.owner1,
    name: 'مكتب الأندلس للعقارات',
    status: 'active',
  });
  const pubRes = await rf._issueCommissionForPublishedActivity({ activityType: 'office', activityId: officeId });
  assert.equal(pubRes.created, true);
  assert.equal(pubRes.commissionAmount, 5000);
  assert.equal(pubRes.commissionRateVersion, 1);

  // Re-running trigger (idempotency) MUST NOT create duplicate commission
  const replayPub = await rf._issueCommissionForPublishedActivity({ activityType: 'office', activityId: officeId });
  assert.equal(replayPub.created, false);
  assert.equal(replayPub.reason, 'already_exists');

  // 3B: Hall (10,000 IQD) — approved WITHOUT active=true -> NO commission; then active=true -> 10,000 IQD!
  const hallId = U('hall_1');
  await db.doc(`booking_venues/${hallId}`).set({
    ownerId: uids.owner1,
    name: 'قاعة الرمادي الكبرى',
    category: 'hall',
    verificationStatus: 'verified',
    active: false, // Approved but NOT published!
  });
  await call('recordReferralAttribution', uids.owner1, {
    referralCode: rep1Code,
    activityType: 'hall',
    activityId: hallId,
    referralSource: 'qr_code',
  });
  const hallUnpub = await rf._issueCommissionForPublishedActivity({ activityType: 'hall', activityId: hallId });
  assert.equal(hallUnpub.created, false);
  assert.equal(hallUnpub.reason, 'not_published');

  await db.doc(`booking_venues/${hallId}`).update({ active: true });
  const hallPub = await rf._issueCommissionForPublishedActivity({ activityType: 'hall', activityId: hallId });
  assert.equal(hallPub.created, true);
  assert.equal(hallPub.commissionAmount, 10000);

  // 3C: Tariff update (hall -> 12,000 IQD, v2) MUST NOT mutate existing v1 commission!
  await call('updateRepresentativeSettings', uids.admin, {
    commissionRates: { hall: 12000 },
  });
  assert.equal((await db.doc(`representative_commissions/venue_${hallId}`).get()).data().commissionAmount, 10000);
  assert.equal((await db.doc(`representative_commissions/venue_${hallId}`).get()).data().commissionRateVersion, 1);

  // New hall published after tariff update gets v2 (12,000 IQD) via Method B Admin Verification (with verified lead/visit + evidenceSummary)!
  const hall2Id = U('hall_2');
  const hall2LeadId = U('lead_hall_2');
  await db.doc(`representative_leads/${hall2LeadId}`).set({
    leadId: hall2LeadId,
    representativeId: uids.rep2,
    activityType: 'hall',
    activityName: 'قاعة الفلوجة الذهبية',
    ownerPhoneNormalized: '+9647705554433',
    visitsCount: 1,
    lastVisitResult: 'زيارة ميدانية وموافقة شفهية من المالك',
    leadStatus: 'under_admin_review',
  });
  await db.doc(`booking_venues/${hall2Id}`).set({
    ownerId: uids.owner2,
    name: 'قاعة الفلوجة الذهبية',
    category: 'hall',
    verificationStatus: 'verified',
    active: true,
  });
  const verifyRes = await call('adminVerifyAttribution', uids.admin, {
    activityType: 'hall',
    activityId: hall2Id,
    decision: 'approve',
    representativeId: uids.rep2,
    leadId: hall2LeadId,
    evidenceSummary: 'تم التحقق بالاتصال بصاحب القاعة ومطابقة سجل الزيارة الميدانية رقم 1',
    reason: 'تم التحقق بالاتصال بصاحب القاعة ومطابقة سجل الزيارة',
  });
  assert.equal(verifyRes.ok, true);
  assert.equal(verifyRes.commissionResult.created, true);
  assert.equal(verifyRes.commissionResult.commissionAmount, 12000);
  assert.equal(verifyRes.commissionResult.commissionRateVersion, 2);
});

test('4. Disputes Freeze Approval, Resolve Without Duplicate Commission, & Finance Approval/Payout Security', async () => {
  const chaletId = U('chalet_disp');
  await db.doc(`booking_venues/${chaletId}`).set({
    ownerId: uids.owner2,
    name: 'شاليه الحبانية',
    category: 'chalet',
    verificationStatus: 'verified',
    active: true,
  });
  await call('recordReferralAttribution', uids.owner2, {
    referralCode: rep1Code,
    activityType: 'chalet',
    activityId: chaletId,
  });
  const issued = await rf._issueCommissionForPublishedActivity({ activityType: 'chalet', activityId: chaletId });
  assert.equal(issued.created, true);
  assert.equal(issued.commissionAmount, 7500);
  const commId = issued.commissionId;

  // Rep1 cannot approve own commission or record payout
  await assert.rejects(
    call('reviewRepresentativeCommission', uids.rep1, { commissionId: commId, status: 'Approved' }),
    e => e.code === 'permission-denied',
  );

  // Open dispute -> freezes approval!
  const disp = await call('openRepresentativeDispute', uids.rep2, {
    activityType: 'chalet',
    activityId: chaletId,
    reason: 'أدّعي استقطاب هذا الشاليه قبل المندوب الأول',
  });
  await assert.rejects(
    call('reviewRepresentativeCommission', uids.finance, { commissionId: commId, status: 'Approved' }),
    e => e.code === 'failed-precondition',
  );

  // Admin resolves dispute -> reassigns single commission to rep2 (NO duplicate commission!)
  await call('resolveRepresentativeDispute', uids.admin, {
    disputeId: disp.disputeId,
    decision: 'resolved_reassigned',
    newRepresentativeId: uids.rep2,
    reason: 'تم تأكيد استقطاب مندوب الفلوجة من صاحب الشاليه',
  });
  const afterDisp = (await db.doc(`representative_commissions/${commId}`).get()).data();
  assert.equal(afterDisp.representativeId, uids.rep2);
  assert.equal(afterDisp.disputeHeld, false);
  assert.equal(afterDisp.status, 'Eligible');

  // Finance Admin approves & records payout
  await call('reviewRepresentativeCommission', uids.finance, { commissionId: commId, status: 'Approved' });
  const payout = await call('recordRepresentativePayout', uids.finance, {
    representativeId: uids.rep2,
    commissionIds: [commId],
    paymentReference: 'ZAIN-REP-2026-001',
    notes: 'صرف عمولة شاليه الحبانية',
  });
  assert.equal(payout.ok, true);
  assert.equal(payout.totalAmount, 7500);

  const paidDoc = (await db.doc(`representative_commissions/${commId}`).get()).data();
  assert.equal(paidDoc.status, 'Paid');
  assert.equal(paidDoc.payoutId, payout.payoutId);

  // Terminate rep2 -> regular user restored, historical paid commission & UID preserved!
  await call('updateRepresentative', uids.admin, {
    representativeId: uids.rep2,
    status: 'terminated',
    reason: 'انتهاء فترة التجربة',
  });
  assert.equal((await db.doc(`users/${uids.rep2}`).get()).data().isRepresentative, false);
  assert.equal((await db.doc(`representative_commissions/${commId}`).get()).data().status, 'Paid');
});

test('5. G21 Security & Consistency: Stranger Dispute Blocked, Self-Referral Rejected, Post-Publish Verify Reassign/Reject Syncs Commission', async () => {
  const venueId = U('chalet_g21');
  await db.doc(`booking_venues/${venueId}`).set({
    ownerId: uids.owner1,
    name: 'شاليه النخيل',
    category: 'chalet',
    verificationStatus: 'verified',
    active: true,
  });
  const strangerUid = U('stranger_1');
  await db.doc(`users/${strangerUid}`).set({ name: 'غريب', isAdmin: false, isBlocked: false, isRepresentative: false });

  // Stranger cannot open dispute on someone else's venue
  await assert.rejects(
    call('openRepresentativeDispute', strangerUid, {
      activityType: 'chalet',
      activityId: venueId,
      reason: 'محاولة تجميد عمولة بدون صفة',
    }),
    e => e.code === 'permission-denied',
  );

  // Representative cannot resolve their own referral code
  const selfResolve = await call('resolveReferralCode', uids.rep1, { referralCode: rep1Code });
  assert.equal(selfResolve.valid, false);
  assert.equal(selfResolve.selfReferral, true);

  // Method B attribution after publication (with visit evidence + evidenceSummary) -> commission created -> reject syncs commission to Rejected
  await db.doc(`representative_visits/${U('visit_g21')}`).set({
    visitId: U('visit_g21'),
    representativeId: uids.rep1,
    activityId: venueId,
    result: 'توثيق زيارة ميدانية لموقع شاليه النخيل',
    visitDateMs: Date.now(),
  });
  await call('adminVerifyAttribution', uids.admin, {
    activityType: 'chalet',
    activityId: venueId,
    decision: 'approve',
    representativeId: uids.rep1,
    evidenceSummary: 'تم التوثيق بناءً على سجل الزيارة الميدانية المربوطة بالنشاط',
    reason: 'إسناد مبدئي للمندوب الأول',
  });
  const commPath = `representative_commissions/venue_${venueId}`;
  assert.equal((await db.doc(commPath).get()).data().representativeId, uids.rep1);

  await call('adminVerifyAttribution', uids.admin, {
    activityType: 'chalet',
    activityId: venueId,
    decision: 'reject',
    reason: 'ثبوت عدم أهلية الإسناد',
  });
  assert.equal((await db.doc(commPath).get()).data().status, 'Rejected');

  // Consecutive scheduled future tariffs increment version monotonically without collision
  const future1 = Date.now() + 3600 * 1000;
  const future2 = Date.now() + 7200 * 1000;
  const s1 = await call('updateRepresentativeSettings', uids.admin, {
    commissionRates: { hall: 13000 },
    effectiveFromMs: future1,
    reason: 'جدولة أولى',
  });
  const s2 = await call('updateRepresentativeSettings', uids.admin, {
    commissionRates: { hall: 14000 },
    effectiveFromMs: future2,
    reason: 'جدولة ثانية',
  });
  assert.notEqual(s1.rateVersion, s2.rateVersion);
});

test('5. G23-B: Join application server-side rejection, audit log, notification, duplicate guard & concurrent approve/reject race', async () => {
  const applicant1 = U('applicant_rej');
  const applicant2 = U('applicant_race');
  await db.doc(`users/${applicant1}`).set({ name: 'متقدم مرفوض', isAdmin: false, isBlocked: false, isRepresentative: false });
  await db.doc(`users/${applicant2}`).set({ name: 'متقدم متزامن', isAdmin: false, isBlocked: false, isRepresentative: false });

  await db.doc(`representative_applications/${applicant1}`).set({
    uid: applicant1,
    fullName: 'متقدم مرفوض',
    phone: '07801110001',
    city: 'الرمادي',
    status: 'pending',
  });
  await db.doc(`representative_applications/${applicant2}`).set({
    uid: applicant2,
    fullName: 'متقدم متزامن',
    phone: '07801110002',
    city: 'الفلوجة',
    status: 'pending',
  });

  // Non-admin cannot reject
  await assert.rejects(
    call('rejectRepresentativeApplication', uids.regular, { userId: applicant1, reason: 'اختبار غير مصرح' }),
    e => e.code === 'permission-denied',
  );

  // Admin rejects applicant1 -> status updated, audit log created, notification queued
  const rejRes = await call('rejectRepresentativeApplication', uids.admin, {
    userId: applicant1,
    reason: 'خبرة غير مكتملة حالياً',
  });
  assert.equal(rejRes.ok, true);
  assert.equal(rejRes.previousStatus, 'pending');
  assert.equal(rejRes.status, 'rejected');
  assert.equal(rejRes.reviewedByUid, uids.admin);

  const app1Snap = (await db.doc(`representative_applications/${applicant1}`).get()).data();
  assert.equal(app1Snap.status, 'rejected');
  assert.equal(app1Snap.rejectionReason, 'خبرة غير مكتملة حالياً');
  assert.equal(app1Snap.reviewedByUid, uids.admin);

  const auditSnap = await db
    .collection('representative_audit_logs')
    .where('entityId', '==', applicant1)
    .where('action', '==', 'rep_application_rejected')
    .get();
  assert.equal(auditSnap.size, 1);
  assert.equal(auditSnap.docs[0].data().actorUid, uids.admin);
  assert.equal(auditSnap.docs[0].data().oldValue.status, 'pending');
  assert.equal(auditSnap.docs[0].data().newValue.status, 'rejected');

  const notifSnap = await db
    .collection('notifications')
    .where('userId', '==', applicant1)
    .where('type', '==', 'representative_application_rejected')
    .get();
  assert.equal(notifSnap.size, 1);
  assert.match(notifSnap.docs[0].data().message, /خبرة غير مكتملة حالياً/);

  // Duplicate reject blocked without creating second audit or notification
  await assert.rejects(
    call('rejectRepresentativeApplication', uids.admin, { userId: applicant1, reason: 'تكرار' }),
    e => e.code === 'failed-precondition',
  );
  const auditAfter = await db
    .collection('representative_audit_logs')
    .where('entityId', '==', applicant1)
    .where('action', '==', 'rep_application_rejected')
    .get();
  assert.equal(auditAfter.size, 1);

  // Concurrent approve (fromJoinRequest: true) vs reject on applicant2 -> STRICTLY one wins, one fails!
  const [raceApprove, raceReject] = await Promise.allSettled([
    call('promoteUserToRepresentative', uids.admin, {
      userId: applicant2,
      assignedAreas: ['fallujah'],
      fromJoinRequest: true,
    }),
    call('rejectRepresentativeApplication', uids.admin, {
      userId: applicant2,
      reason: 'رفض متزامن',
    }),
  ]);
  const fulfilled = [raceApprove, raceReject].filter(x => x.status === 'fulfilled');
  const rejected = [raceApprove, raceReject].filter(x => x.status === 'rejected');
  assert.equal(fulfilled.length, 1);
  assert.equal(rejected.length, 1);

  const finalApp2 = (await db.doc(`representative_applications/${applicant2}`).get()).data();
  const finalRep2 = await db.doc(`representatives/${applicant2}`).get();
  if (raceApprove.status === 'fulfilled') {
    assert.equal(finalApp2.status, 'approved');
    assert.equal(finalRep2.exists, true);
  } else {
    assert.equal(finalApp2.status, 'rejected');
    assert.equal(finalRep2.exists, false);
  }
});
