'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  throw new Error('Isolated demo-aqar Firestore emulator required');
}

if (!getApps().length) {
  initializeApp({ projectId: 'demo-aqar' });
}
const db = getFirestore();

const {
  _rpSaveProjectCore,
  _rpAssignProjectRoleCore,
  _rpSaveStructureCore,
  _rpSubmitMediationRequestCore,
  _rpSendMediationMessageCore,
  _rpManageOfferCore,
  _rpManageReservationCore,
  _rpManageSaleAndCommissionCore,
  _rpManageDocumentAndComplaintCore,
  _rpGetDashboardMetricsAndReportsCore,
  _rpManageAppointmentCore,
  _rpSendAppointmentRemindersCore,
} = require('./residential_projects_functions');
const { baghdadDateTimeToUtcMs } = require('./residential_projects_policy');

function callReq(uid, data) {
  return { auth: uid ? { uid } : null, data };
}

function makeEmulatorJwt(uid) {
  const b64 = (obj) => Buffer.from(JSON.stringify(obj)).toString('base64url');
  const header = b64({ alg: 'none', typ: 'JWT' });
  const payload = b64({
    iss: 'https://securetoken.google.com/demo-aqar',
    aud: 'demo-aqar',
    sub: uid,
    user_id: uid,
    iat: Math.floor(Date.now() / 1000),
    exp: Math.floor(Date.now() / 1000) + 3600,
  });
  return `${header}.${payload}.`;
}

async function emuRest(uid, method, docPath, body = null) {
  const host = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
  const url = `http://${host}/v1/projects/demo-aqar/databases/(default)/documents/${docPath}`;
  const headers = { 'Content-Type': 'application/json' };
  if (uid) headers.Authorization = `Bearer ${makeEmulatorJwt(uid)}`;
  const res = await fetch(url, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  return res.status;
}

test('G59 End-to-End Residential Projects, Central Mediation, Concurrency, Commission & 4-Role RBAC', async () => {
  const host = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
  await fetch(`http://${host}/emulator/v1/projects/demo-aqar/databases/(default)/documents`, { method: 'DELETE' });

  const adminUid = 'g59_admin_1';
  const managerUid = 'g59_manager_1';
  const otherManagerUid = 'g59_manager_other';
  const ownerUid = 'g59_owner_1';
  const customerUid = 'g59_customer_1';

  await Promise.all([
    db.collection('users').doc(adminUid).set({ name: 'الإدارة', isAdmin: true }),
    db.collection('users').doc(managerUid).set({ name: 'مشرف 1', isAdmin: false }),
    db.collection('users').doc(otherManagerUid).set({ name: 'مشرف 2', isAdmin: false, canManageResidentialProjects: true, assignedResidentialProjectIds: ['unrelated_proj'] }),
    db.collection('users').doc(ownerUid).set({ name: 'مالك 1', isAdmin: false }),
    db.collection('users').doc(customerUid).set({ name: 'عميل 1', isAdmin: false }),
  ]);

  // 1. Admin creates project WITHOUT owner first, then attaches owner & manager preserving UIDs
  const pCreated = await _rpSaveProjectCore(callReq(adminUid, {
    name: 'مجمع النخيل السكني',
    city: 'الرمادي',
    area: 'التأميم',
    status: 'published',
    priceApproved: true,
    startingPrice: 85000000,
    existingAmenities: ['أمن 24 ساعة', 'كهرباء وطنية'],
    plannedAmenities: ['مدرسة دولية', 'نادي رياضي'],
  }), { firestore: db });
  assert.ok(pCreated.projectId);
  assert.equal(pCreated.ownerUid, null);

  // Non-admin cannot create project
  await assert.rejects(
    () => _rpSaveProjectCore(callReq(ownerUid, { name: 'غير مصرح' }), { firestore: db }),
    /محصورة بالإدارة/
  );

  // Attach owner & manager preserving existing UIDs
  await _rpAssignProjectRoleCore(callReq(adminUid, { targetUid: ownerUid, role: 'owner', projectIds: [pCreated.projectId] }), { firestore: db });
  await _rpAssignProjectRoleCore(callReq(adminUid, { targetUid: managerUid, role: 'manager', projectIds: [pCreated.projectId] }), { firestore: db });

  // 2. Building -> Floor -> Unit hierarchy + Owner sensitive price edit protection
  const b = await _rpSaveStructureCore(callReq(ownerUid, { entityType: 'building', projectId: pCreated.projectId, name: 'عمارة A', floorsCount: 5 }), { firestore: db });
  const f = await _rpSaveStructureCore(callReq(ownerUid, { entityType: 'floor', projectId: pCreated.projectId, buildingId: b.buildingId, floorNumber: 2 }), { firestore: db });
  const u = await _rpSaveStructureCore(callReq(adminUid, {
    entityType: 'unit', projectId: pCreated.projectId, buildingId: b.buildingId, floorId: f.floorId,
    unitNumber: 'A-201', unitType: 'apartment', grossArea: 140, bedrooms: 3, price: 95000000, status: 'available',
  }), { firestore: db });
  assert.equal(u.status, 'available');

  // Owner tries to change live price directly -> held in pendingPriceProposal without mutating live price!
  const priceEdit = await _rpSaveStructureCore(callReq(ownerUid, {
    entityType: 'unit', projectId: pCreated.projectId, buildingId: b.buildingId, floorId: f.floorId,
    unitId: u.unitId, unitNumber: 'A-201', unitType: 'apartment', price: 120000000, status: 'available',
  }), { firestore: db });
  assert.equal(priceEdit.pendingApproval, true);
  const uDocAfter = (await db.collection('rp_units').doc(u.unitId).get()).data();
  assert.equal(uDocAfter.price, 95000000);
  assert.equal(uDocAfter.pendingPriceProposal, 120000000);

  // 3. Customer submits Mediation Request -> PII strictly isolated in rp_customers_private
  const reqRes = await _rpSubmitMediationRequestCore(callReq(customerUid, {
    projectId: pCreated.projectId, unitId: u.unitId, requestType: 'buy',
    customerName: 'أحمد الزبيدي', customerPhone: '07701234567', budget: 95000000, paymentMethod: 'cash',
  }), { firestore: db });
  assert.ok(reqRes.requestId);

  // 4. Dual-channel messaging & Anti-contact-leakage blocking
  await assert.rejects(
    () => _rpSendMediationMessageCore(callReq(customerUid, { requestId: reqRes.requestId, channel: 'customer', text: 'تواصل معي 07701234567' }), { firestore: db }),
    /يُمنع مشاركة أرقام الهواتف/
  );
  await assert.rejects(
    () => _rpSendMediationMessageCore(callReq(ownerUid, { requestId: reqRes.requestId, channel: 'customer', text: 'مرحباً' }), { firestore: db }),
    /قناة المالك/
  );
  await _rpSendMediationMessageCore(callReq(managerUid, { requestId: reqRes.requestId, channel: 'customer', text: 'ملاحظة داخلية', isInternalNote: true }), { firestore: db });
  await _rpSendMediationMessageCore(callReq(customerUid, { requestId: reqRes.requestId, channel: 'customer', text: 'هل الشقة متاحة للمعاينة؟' }), { firestore: db });

  // 5. Offer workflow
  const offer = await _rpManageOfferCore(callReq(ownerUid, { requestId: reqRes.requestId, action: 'create', offeredPrice: 94000000, terms: 'تسليم خلال 6 أشهر' }), { firestore: db });
  await _rpManageOfferCore(callReq(managerUid, { requestId: reqRes.requestId, action: 'forward', offerId: offer.offerId }), { firestore: db });

  // 6. Concurrent Double-Reservation Race + Idempotency + Admin-only approval
  const [r1, r2] = await Promise.allSettled([
    _rpManageReservationCore(callReq(managerUid, { action: 'create', projectId: pCreated.projectId, unitId: u.unitId, requestId: reqRes.requestId, idempotencyKey: 'race_key_1' }), { firestore: db }),
    _rpManageReservationCore(callReq(managerUid, { action: 'create', projectId: pCreated.projectId, unitId: u.unitId, requestId: reqRes.requestId, idempotencyKey: 'race_key_2' }), { firestore: db }),
  ]);
  const succeededRes = [r1, r2].filter((x) => x.status === 'fulfilled');
  const rejectedRes = [r1, r2].filter((x) => x.status === 'rejected');
  assert.equal(succeededRes.length, 1, 'Exactly one concurrent reservation must succeed');
  assert.equal(rejectedRes.length, 1, 'Second concurrent reservation must fail atomically');
  const reservationId = succeededRes[0].value.reservationId;

  // Idempotency retry returns same reservation
  const idempRetry = await _rpManageReservationCore(callReq(managerUid, {
    action: 'create', projectId: pCreated.projectId, unitId: u.unitId, requestId: reqRes.requestId,
    idempotencyKey: succeededRes[0].value.reservationId.startsWith('res_') ? (r1.status === 'fulfilled' ? 'race_key_1' : 'race_key_2') : 'race_key_1',
  }), { firestore: db });
  assert.equal(idempRetry.idempotent, true);

  // Manager CANNOT approve final reservation
  await assert.rejects(
    () => _rpManageReservationCore(callReq(managerUid, { action: 'admin_approve', reservationId }), { firestore: db }),
    /محصور بالإدارة/
  );
  await _rpManageReservationCore(callReq(adminUid, { action: 'admin_approve', reservationId }), { firestore: db });

  // 7. Sale & Commission Agreement (Admin-only approval & commission)
  const ag = await _rpManageSaleAndCommissionCore(callReq(adminUid, {
    action: 'save_agreement', projectId: pCreated.projectId, commissionType: 'percentage', ratePercent: 2,
  }), { firestore: db });
  const salePrep = await _rpManageSaleAndCommissionCore(callReq(managerUid, {
    action: 'prepare_sale', projectId: pCreated.projectId, unitId: u.unitId, requestId: reqRes.requestId, reservationId, agreedPrice: 94000000,
  }), { firestore: db });

  await assert.rejects(
    () => _rpManageSaleAndCommissionCore(callReq(managerUid, { action: 'admin_complete_sale', saleId: salePrep.saleId, agreementId: ag.agreementId }), { firestore: db }),
    /محصور بالإدارة/
  );
  await assert.rejects(
    () => _rpManageSaleAndCommissionCore(callReq(ownerUid, { action: 'admin_complete_sale', saleId: salePrep.saleId, agreementId: ag.agreementId }), { firestore: db }),
    /محصور بالإدارة/
  );

  const completed = await _rpManageSaleAndCommissionCore(callReq(adminUid, {
    action: 'admin_complete_sale', saleId: salePrep.saleId, agreementId: ag.agreementId,
  }), { firestore: db });
  assert.equal(completed.netCommission, 1880000);

  // Block hard delete of project linked to completed sale
  await assert.rejects(
    () => _rpSaveProjectCore(callReq(adminUid, { action: 'delete', projectId: pCreated.projectId }), { firestore: db }),
    /لا يمكن الحذف النهائي/
  );

  // 8. Owner Dashboard MUST sanitize all customer PII
  const ownerDash = await _rpGetDashboardMetricsAndReportsCore(callReq(ownerUid, {}), { firestore: db });
  assert.equal(ownerDash.requests.length, 1);
  assert.equal(ownerDash.requests[0].customerPhone, undefined);
  assert.equal(ownerDash.requests[0].customerUid, undefined);

  // 9. Private Document & Complaint
  const docSub = await _rpManageDocumentAndComplaintCore(callReq(ownerUid, {
    mode: 'submit_doc', projectId: pCreated.projectId, docType: 'building_permit', storagePath: `rp_documents/${pCreated.projectId}/permit.pdf`,
  }), { firestore: db });
  assert.equal(docSub.status, 'pending_review');

  // 10. Adversarial Firestore Rules RBAC Checks across all 4 roles via Emulator REST API
  assert.equal(await emuRest(ownerUid, 'GET', `rp_customers_private/${reqRes.requestId}`), 403, 'Owner must NOT read customer PII');
  assert.equal(await emuRest(ownerUid, 'GET', `rp_requests/${reqRes.requestId}`), 403, 'Owner must NOT read raw rp_requests');
  assert.equal(await emuRest(managerUid, 'GET', `rp_customers_private/${reqRes.requestId}`), 200, 'Assigned Manager CAN read customer PII');
  assert.equal(await emuRest(otherManagerUid, 'GET', `rp_customers_private/${reqRes.requestId}`), 403, 'Unassigned Manager must NOT read customer PII');
  assert.equal(await emuRest(managerUid, 'GET', `rp_commissions/${completed.commissionId}`), 403, 'Manager must NOT read commissions');
  assert.equal(await emuRest(null, 'GET', `rp_documents/${docSub.documentId}`), 403, 'Public must NOT read private documents');
  assert.equal(await emuRest(customerUid, 'GET', `rp_documents/${docSub.documentId}`), 403, 'Customer must NOT read private documents');
  assert.equal(await emuRest(adminUid, 'GET', `rp_commissions/${completed.commissionId}`), 200, 'Admin CAN read commissions');
  assert.equal(await emuRest(null, 'GET', `rp_projects/${pCreated.projectId}`), 200, 'Public CAN read published project');
  assert.equal(
    await emuRest(customerUid, 'PATCH', `rp_units/${u.unitId}`, { fields: { status: { stringValue: 'available' } } }),
    403,
    'Client must NOT directly mutate rp_units'
  );
  assert.equal(
    await emuRest(customerUid, 'PATCH', `users/${customerUid}?updateMask.fieldPaths=canManageResidentialProjects`, {
      fields: { canManageResidentialProjects: { booleanValue: true } },
    }),
    403,
    'Client must NOT self-escalate canManageResidentialProjects'
  );

  // 11. G60 Regression Checks:
  // a) Reject contact leakage in project description, unit paymentPlan, document filename
  await assert.rejects(
    () => _rpSaveProjectCore(callReq(adminUid, {
      name: 'مشروع تسريب', description: 'تواصل عبر https://personal-broker.iq', status: 'draft',
    }), { firestore: db }),
    /لا يجوز تضمين/
  );
  await assert.rejects(
    () => _rpSaveStructureCore(callReq(adminUid, {
      entityType: 'unit', projectId: pCreated.projectId, buildingId: b.buildingId, floorId: f.floorId,
      unitNumber: 'Z-9', unitType: 'apartment', price: 80000000, paymentPlan: 'اتصل 0770*123*4567',
    }), { firestore: db }),
    /لا يجوز تضمين/
  );
  await assert.rejects(
    () => _rpManageDocumentAndComplaintCore(callReq(ownerUid, {
      mode: 'submit_doc', projectId: pCreated.projectId, docType: 'master_plan',
      fileName: 'call_07801112233.pdf', storagePath: `rp_documents/${pCreated.projectId}/call_07801112233.pdf`,
    }), { firestore: db }),
    /لا يجوز تضمين/
  );

  // b) Reject fake reservation deposit when no approved residential deposit policy exists
  const u2 = await _rpSaveStructureCore(callReq(adminUid, {
    entityType: 'unit', projectId: pCreated.projectId, buildingId: b.buildingId, floorId: f.floorId,
    unitNumber: 'A-102', unitType: 'apartment', price: 150000000, status: 'available',
  }), { firestore: db });
  await assert.rejects(
    () => _rpManageReservationCore(callReq(managerUid, {
      action: 'create', projectId: pCreated.projectId, unitId: u2.unitId, requestId: reqRes.requestId,
      depositAmount: 50000, idempotencyKey: 'fake_dep_test',
    }), { firestore: db }),
    /لا يوجد عربون أو رسوم مالية/
  );

  // c) Offer respond (Customer accepts forwarded offer)
  const offer2 = await _rpManageOfferCore(callReq(managerUid, {
    action: 'create', requestId: reqRes.requestId, offeredPrice: 150000000, terms: 'سعر شرائح',
  }), { firestore: db });
  await _rpManageOfferCore(callReq(managerUid, { action: 'forward', requestId: reqRes.requestId, offerId: offer2.offerId }), { firestore: db });
  const resp = await _rpManageOfferCore(callReq(customerUid, {
    action: 'respond', requestId: reqRes.requestId, offerId: offer2.offerId, decision: 'accepted', responseNote: 'موافق على العرض',
  }), { firestore: db });
  assert.equal(resp.status, 'accepted');

  // d) Tiered commission + agreement lock when linked to completed sale
  const tieredAg = await _rpManageSaleAndCommissionCore(callReq(adminUid, {
    action: 'save_agreement',
    projectId: pCreated.projectId,
    commissionType: 'tiered',
    tiers: [{ upTo: 100000000, ratePercent: 2 }, { upTo: null, ratePercent: 1 }],
  }), { firestore: db });
  const sale2 = await _rpManageSaleAndCommissionCore(callReq(managerUid, {
    action: 'prepare_sale', projectId: pCreated.projectId, unitId: u2.unitId, requestId: reqRes.requestId, agreedPrice: 150000000,
    idempotencyKey: 'sale_tiered_u2',
  }), { firestore: db });
  const comp2 = await _rpManageSaleAndCommissionCore(callReq(adminUid, {
    action: 'admin_complete_sale', saleId: sale2.saleId, agreementId: tieredAg.agreementId,
  }), { firestore: db });
  assert.equal(comp2.netCommission, 2500000);
  assert.equal(comp2.ownerUid, ownerUid);

  // Updating agreement linked to completed sale MUST require overrideReason
  await assert.rejects(
    () => _rpManageSaleAndCommissionCore(callReq(adminUid, {
      action: 'save_agreement', agreementId: tieredAg.agreementId, projectId: pCreated.projectId,
      commissionType: 'fixed', fixedAmount: 1000000,
    }), { firestore: db }),
    /overrideReason/
  );

  // e) Document review requires reason on reject & approved doc cannot be deleted
  await assert.rejects(
    () => _rpManageDocumentAndComplaintCore(callReq(adminUid, {
      mode: 'review_doc', documentId: docSub.documentId, status: 'rejected',
    }), { firestore: db }),
    /سبب الرفض/
  );
  await _rpManageDocumentAndComplaintCore(callReq(adminUid, {
    mode: 'review_doc', documentId: docSub.documentId, status: 'approved', reviewNote: 'مكتمل ومطابق',
  }), { firestore: db });
  await assert.rejects(
    () => _rpManageDocumentAndComplaintCore(callReq(adminUid, {
      mode: 'delete_doc', documentId: docSub.documentId,
    }), { firestore: db }),
    /لا يمكن حذف مستند معتمد/
  );

  // 12. G61 Calendar Appointment System: Free/Zero-Deposit, Unit Status Untouched, Atomic Slot Conflict, 4-Role RBAC
  const u3 = await _rpSaveStructureCore(callReq(adminUid, {
    entityType: 'unit', projectId: pCreated.projectId, buildingId: b.buildingId, floorId: f.floorId,
    unitNumber: 'A-103', unitType: 'apartment', price: 110000000, status: 'available',
  }), { firestore: db });

  // Reject any deposit/fee on appointment (using deterministic Asia/Baghdad fixed clock so test never flakes with wall-clock time)
  const FIXED_NOW_MS = baghdadDateTimeToUtcMs('2026-12-28', '08:00'); // 05:00 UTC
  const apptOpts = { firestore: db, nowMs: FIXED_NOW_MS };
  const futureApptDate = '2026-12-29';
  await assert.rejects(
    () => _rpManageAppointmentCore(callReq(customerUid, {
      action: 'request', projectId: pCreated.projectId, unitId: u3.unitId,
      requestedDate: futureApptDate, requestedTime: '10:00', depositAmount: 50000,
    }), apptOpts),
    /مجاني بالكامل/
  );

  // Customer requests free appointment + idempotency check
  const appt1 = await _rpManageAppointmentCore(callReq(customerUid, {
    action: 'request', projectId: pCreated.projectId, unitId: u3.unitId,
    requestedDate: futureApptDate, requestedTime: '10:00', appointmentType: 'unit_viewing',
    customerNotes: 'أرغب بمعاينة الشقة صباحاً', idempotencyKey: 'g61_appt_1',
  }), apptOpts);
  assert.equal(appt1.status, 'pending_review');
  assert.equal(appt1.depositAmount, 0);
  assert.equal(appt1.paymentRequired, false);

  const appt1Retry = await _rpManageAppointmentCore(callReq(customerUid, {
    action: 'request', projectId: pCreated.projectId, unitId: u3.unitId,
    requestedDate: futureApptDate, requestedTime: '10:00', appointmentType: 'unit_viewing',
    idempotencyKey: 'g61_appt_1',
  }), apptOpts);
  assert.equal(appt1Retry.idempotent, true);
  assert.equal(appt1Retry.appointmentId, appt1.appointmentId);

  // Customer & Manager CANNOT confirm appointment (Admin ONLY)
  await assert.rejects(
    () => _rpManageAppointmentCore(callReq(customerUid, { action: 'admin_confirm', appointmentId: appt1.appointmentId }), apptOpts),
    /محصور بالإدارة/
  );
  await assert.rejects(
    () => _rpManageAppointmentCore(callReq(managerUid, { action: 'admin_confirm', appointmentId: appt1.appointmentId }), apptOpts),
    /محصور بالإدارة/
  );

  // Admin confirms appt1; second appointment at SAME manager+date+time MUST fail conflict check!
  const conf1 = await _rpManageAppointmentCore(callReq(adminUid, {
    action: 'admin_confirm', appointmentId: appt1.appointmentId, managerUid,
  }), apptOpts);
  assert.equal(conf1.status, 'confirmed');

  // Verify unit status NEVER changed to reserved/sold because of appointment!
  const u3Snap = await db.collection('rp_units').doc(u3.unitId).get();
  assert.equal(u3Snap.data().status, 'available');

  const appt2 = await _rpManageAppointmentCore(callReq(customerUid, {
    action: 'request', projectId: pCreated.projectId, unitId: u3.unitId,
    requestedDate: futureApptDate, requestedTime: '10:00', appointmentType: 'project_viewing',
    idempotencyKey: 'g61_appt_2_conflict',
  }), apptOpts);
  await assert.rejects(
    () => _rpManageAppointmentCore(callReq(adminUid, {
      action: 'admin_confirm', appointmentId: appt2.appointmentId, managerUid,
    }), apptOpts),
    /تعارض في جدول المشرف/
  );

  // Admin proposes alternative for appt2 -> Customer accepts -> Rescheduled
  const alt = await _rpManageAppointmentCore(callReq(adminUid, {
    action: 'admin_propose_alternative', appointmentId: appt2.appointmentId,
    alternativeDate: '2026-12-29', alternativeTime: '11:30', managerUid,
  }), apptOpts);
  assert.equal(alt.status, 'customer_confirmation_pending');
  const acc = await _rpManageAppointmentCore(callReq(customerUid, {
    action: 'customer_accept_alternative', appointmentId: appt2.appointmentId,
  }), apptOpts);
  assert.equal(acc.status, 'rescheduled');

  // Manager completes appt1
  const done1 = await _rpManageAppointmentCore(callReq(managerUid, {
    action: 'complete', appointmentId: appt1.appointmentId, meetingOutcome: 'تمت المعاينة بنجاح',
  }), apptOpts);
  assert.equal(done1.status, 'completed');

  // Firestore Rules RBAC on rp_appointments & rp_appointment_slots
  assert.equal(await emuRest(adminUid, 'GET', `rp_appointments/${appt1.appointmentId}`), 200);
  assert.equal(await emuRest(managerUid, 'GET', `rp_appointments/${appt1.appointmentId}`), 200);
  assert.equal(await emuRest(customerUid, 'GET', `rp_appointments/${appt1.appointmentId}`), 200);
  assert.equal(await emuRest(ownerUid, 'GET', `rp_appointments/${appt1.appointmentId}`), 403, 'Owner must NOT read raw rp_appointments');
  assert.equal(await emuRest(otherManagerUid, 'GET', `rp_appointments/${appt1.appointmentId}`), 403, 'Unassigned Manager must NOT read rp_appointments');
  assert.equal(await emuRest(null, 'GET', `rp_appointments/${appt1.appointmentId}`), 403, 'Public must NOT read rp_appointments');
  assert.equal(
    await emuRest(customerUid, 'PATCH', `rp_appointments/${appt1.appointmentId}`, { fields: { status: { stringValue: 'confirmed' } } }),
    403,
    'Customer must NOT directly mutate rp_appointments'
  );

  // 13. G62 Scheduled Reminders (All 10 Scenarios), Concurrent 2-Scheduler Race, 2 Different Managers, Reject Alternative, Retry-After-Fail
  // a) Customer rejects proposed alternative -> returns to pending_review with ZERO slot lock
  const apptRejAlt = await _rpManageAppointmentCore(callReq(customerUid, {
    action: 'request', projectId: pCreated.projectId, unitId: u3.unitId,
    requestedDate: '2026-12-30', requestedTime: '14:00', appointmentType: 'project_discussion',
    idempotencyKey: 'g62_rej_alt',
  }), apptOpts);
  await _rpManageAppointmentCore(callReq(adminUid, {
    action: 'admin_propose_alternative', appointmentId: apptRejAlt.appointmentId,
    alternativeDate: '2026-12-30', alternativeTime: '16:00', managerUid,
  }), apptOpts);
  const rejAltOut = await _rpManageAppointmentCore(callReq(customerUid, {
    action: 'customer_reject_alternative', appointmentId: apptRejAlt.appointmentId, reason: 'لا يناسبني',
  }), apptOpts);
  assert.equal(rejAltOut.status, 'pending_review');

  // b) Two DIFFERENT managers CAN confirm the SAME date/time simultaneously (no false cross-manager collision)
  const apptMgrA = await _rpManageAppointmentCore(callReq(customerUid, {
    action: 'request', projectId: pCreated.projectId, unitId: u3.unitId,
    requestedDate: '2026-12-31', requestedTime: '11:00', appointmentType: 'project_viewing',
    idempotencyKey: 'g62_mgr_a',
  }), apptOpts);
  const apptMgrB = await _rpManageAppointmentCore(callReq(customerUid, {
    action: 'request', projectId: pCreated.projectId, unitId: u3.unitId,
    requestedDate: '2026-12-31', requestedTime: '11:00', appointmentType: 'unit_viewing',
    idempotencyKey: 'g62_mgr_b',
  }), apptOpts);
  const [confA, confB] = await Promise.all([
    _rpManageAppointmentCore(callReq(adminUid, { action: 'admin_confirm', appointmentId: apptMgrA.appointmentId, managerUid }), apptOpts),
    _rpManageAppointmentCore(callReq(adminUid, { action: 'admin_confirm', appointmentId: apptMgrB.appointmentId, managerUid: otherManagerUid }), apptOpts),
  ]);
  assert.equal(confA.status, 'confirmed');
  assert.equal(confB.status, 'confirmed');

  // c) Scheduled Reminder Engine: due vs not-due, concurrent 2-scheduler race (sends ONCE), reschedule resets reminder, cancel blocks reminder, failure + safe retry
  const apptAtMs = baghdadDateTimeToUtcMs('2026-12-31', '11:00'); // 08:00 UTC
  // 1. Not yet due (3 hours before = 05:00 UTC)
  const runTooEarly = await _rpSendAppointmentRemindersCore({ firestore: db, nowMs: apptAtMs - 180 * 60 * 1000 });
  assert.equal(runTooEarly.sent, 0);

  // 2. Cancel apptMgrB before reminder fires -> MUST NOT send reminder for apptMgrB!
  await _rpManageAppointmentCore(callReq(customerUid, { action: 'cancel', appointmentId: apptMgrB.appointmentId }), apptOpts);

  // 3. Transient failure on first attempt for apptMgrA -> marks failed_retryable, then safe retry succeeds!
  let failOnce = true;
  const runFail = await _rpSendAppointmentRemindersCore({
    firestore: db,
    nowMs: apptAtMs - 60 * 60 * 1000,
    emitNotificationOverride: async () => {
      if (failOnce) {
        failOnce = false;
        throw new Error('transient_fcm_error');
      }
    },
  });
  assert.equal(runFail.failed, 1);

  // 4. Concurrent 2-scheduler race on apptMgrA (60 min before = 07:00 UTC) -> EXACTLY ONE succeeds, ZERO duplicates!
  const [race1, race2] = await Promise.all([
    _rpSendAppointmentRemindersCore({ firestore: db, nowMs: apptAtMs - 60 * 60 * 1000 }),
    _rpSendAppointmentRemindersCore({ firestore: db, nowMs: apptAtMs - 60 * 60 * 1000 }),
  ]);
  assert.equal(race1.sent + race2.sent, 1, 'Concurrent schedulers must send reminder exactly once');

  // 5. Repeat run after sent -> 0 sent (idempotent)
  const runRepeat = await _rpSendAppointmentRemindersCore({ firestore: db, nowMs: apptAtMs - 30 * 60 * 1000 });
  assert.equal(runRepeat.sent, 0);

  // 6. Reschedule apptMgrA to 2027-01-02 15:00 Baghdad -> resets reminderStatus to pending & increments revision -> sends new reminder!
  const resched = await _rpManageAppointmentCore(callReq(adminUid, {
    action: 'admin_reschedule', appointmentId: apptMgrA.appointmentId,
    confirmedDate: '2027-01-02', confirmedTime: '15:00', managerUid,
  }), apptOpts);
  assert.equal(resched.status, 'rescheduled');
  const newAtMs = baghdadDateTimeToUtcMs('2027-01-02', '15:00');
  const runAfterResched = await _rpSendAppointmentRemindersCore({ firestore: db, nowMs: newAtMs - 60 * 60 * 1000 });
  assert.equal(runAfterResched.sent, 1, 'Rescheduled appointment must receive fresh reminder for new slot');

  // 7. G63 + G163: Deterministic Asia/Baghdad day-boundary & past-slot validation + no_show transition
  await assert.rejects(
    () => _rpManageAppointmentCore(callReq(customerUid, {
      action: 'request', projectId: pCreated.projectId, unitId: u3.unitId,
      requestedDate: '2020-01-01', requestedTime: '10:00', appointmentType: 'project_viewing',
    }), apptOpts),
    /تاريخ أو وقت سابق/
  );
  // G163: Asia/Baghdad UTC+3 midnight rollover boundary (21:30 UTC on Dec 30 == 00:30 Baghdad on Dec 31)
  const baghdadRolloverUtcMs = Date.UTC(2026, 11, 30, 21, 30, 0);
  await assert.rejects(
    () => _rpManageAppointmentCore(callReq(customerUid, {
      action: 'request', projectId: pCreated.projectId, unitId: u3.unitId,
      requestedDate: '2026-12-30', requestedTime: '23:30', appointmentType: 'project_viewing',
      idempotencyKey: 'g163_tz_past',
    }), { firestore: db, nowMs: baghdadRolloverUtcMs }),
    /تاريخ أو وقت سابق/
  );
  const tzFutureAppt = await _rpManageAppointmentCore(callReq(customerUid, {
    action: 'request', projectId: pCreated.projectId, unitId: u3.unitId,
    requestedDate: '2026-12-31', requestedTime: '01:00', appointmentType: 'project_viewing',
    idempotencyKey: 'g163_tz_future',
  }), { firestore: db, nowMs: baghdadRolloverUtcMs });
  assert.equal(tzFutureAppt.status, 'pending_review');

  const noShowOut = await _rpManageAppointmentCore(callReq(managerUid, {
    action: 'no_show', appointmentId: apptMgrA.appointmentId, meetingOutcome: 'لم يحضر العميل',
  }), apptOpts);
  assert.equal(noShowOut.status, 'no_show');

  // 8. G129: Prevent duplicate & concurrent duplicate unitNumber within same project/building
  await assert.rejects(
    () => _rpSaveStructureCore(callReq(adminUid, {
      entityType: 'unit', projectId: pCreated.projectId, buildingId: b.buildingId, floorId: f.floorId,
      unitNumber: 'a-102', unitType: 'apartment', price: 150000000, status: 'available',
    }), { firestore: db }),
    /مستخدم مسبقاً/
  );
  const raceUnits = await Promise.allSettled([
    _rpSaveStructureCore(callReq(adminUid, {
      entityType: 'unit', projectId: pCreated.projectId, buildingId: b.buildingId, floorId: f.floorId,
      unitNumber: 'RACE-101', unitType: 'apartment', price: 130000000, status: 'available',
    }), { firestore: db }),
    _rpSaveStructureCore(callReq(adminUid, {
      entityType: 'unit', projectId: pCreated.projectId, buildingId: b.buildingId, floorId: f.floorId,
      unitNumber: 'race-101', unitType: 'apartment', price: 130000000, status: 'available',
    }), { firestore: db }),
  ]);
  const raceSuccess = raceUnits.filter((r) => r.status === 'fulfilled').length;
  const raceRejected = raceUnits.filter((r) => r.status === 'rejected').length;
  assert.equal(raceSuccess, 1, 'Exactly one concurrent unitNumber creation must succeed');
  assert.equal(raceRejected, 1, 'Duplicate concurrent unitNumber creation must be rejected');
});
