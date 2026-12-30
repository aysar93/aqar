'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { getFirestore, FieldValue, FieldPath } = require('firebase-admin/firestore');
const crypto = require('crypto');
const {
  PROJECT_STATUSES,
  UNIT_TYPES,
  UNIT_STATUSES,
  REQUEST_TYPES,
  DOCUMENT_TYPES,
  DOCUMENT_STATUSES,
  APPOINTMENT_TYPES,
  APPOINTMENT_STATUSES,
  isValidAppointmentDate,
  isValidAppointmentTime,
  canAppointmentTransition,
  sanitizeAppointmentForOwner,
  baghdadDateTimeToUtcMs,
  isAppointmentReminderDue,
  COMMISSION_STATUSES,
  detectContactLeakage,
  sanitizeNotificationText,
  calculateProjectCommission,
  canUnitTransitionToReserved,
  canUnitTransitionToSold,
  sanitizeRequestForOwner,
} = require('./residential_projects_policy');

function getDb(opts) {
  return (opts && opts.firestore) || getFirestore();
}

function requireAuth(request) {
  const uid = request?.auth?.uid;
  if (!uid) {
    throw new HttpsError('unauthenticated', 'يرجى تسجيل الدخول أولاً');
  }
  return uid;
}

async function getActorContext(db, uid) {
  const snap = await db.collection('users').doc(uid).get();
  if (!snap.exists) {
    throw new HttpsError('permission-denied', 'حساب المستخدم غير موجود');
  }
  const u = snap.data() || {};
  if (u.isBlocked === true || u.accountDisabled === true || u.accountStatus === 'suspended') {
    throw new HttpsError('permission-denied', 'الحساب مقيد ولا يمكنه تنفيذ هذه العملية');
  }
  return {
    uid,
    isAdmin: u.isAdmin === true,
    isManager: u.canManageResidentialProjects === true,
    isOwner: u.isResidentialProjectOwner === true,
    assignedProjectIds: Array.isArray(u.assignedResidentialProjectIds)
      ? u.assignedResidentialProjectIds.map(String)
      : [],
    ownedProjectIds: Array.isArray(u.ownedResidentialProjectIds)
      ? u.ownedResidentialProjectIds.map(String)
      : [],
    name: String(u.name || '').trim(),
  };
}

function assertManagerProjectAccess(actor, projectId) {
  if (actor.isAdmin) return;
  if (actor.isManager && actor.assignedProjectIds.includes(projectId)) return;
  throw new HttpsError('permission-denied', 'غير مصرح لك بالوصول إلى هذا المشروع');
}

function assertOwnerProjectAccess(actor, projectId, projectData) {
  if (actor.isAdmin) return;
  if (
    actor.isOwner &&
    (actor.ownedProjectIds.includes(projectId) ||
      (projectData && projectData.ownerUid === actor.uid))
  ) {
    return;
  }
  throw new HttpsError('permission-denied', 'غير مصرح لك بإدارة هذا المشروع');
}

async function writeAudit(db, { action, actorUid, actorRole, projectId = null, targetType, targetId, details = {} }) {
  await db.collection('rp_audit_logs').add({
    action,
    actorUid,
    actorRole,
    projectId,
    targetType,
    targetId,
    details,
    createdAt: FieldValue.serverTimestamp(),
  });
}

async function emitNotification(db, { recipientUid, targetRole = null, title, body, type, projectId = null, requestId = null, dedupeKey = null }) {
  if (!recipientUid) return;
  const safeTitle = sanitizeNotificationText(title);
  const safeBody = sanitizeNotificationText(body);
  const rawKey = dedupeKey || `${type}_${projectId || 'na'}_${requestId || 'na'}_${recipientUid}`;
  const notifId = `rp_notif_${crypto.createHash('sha256').update(rawKey).digest('hex').slice(0, 24)}`;
  await db.collection('notifications').doc(notifId).set({
    userId: recipientUid,
    recipientId: recipientUid,
    system: 'residential_projects',
    ...(targetRole ? { targetRole } : {}),
    title: safeTitle,
    body: safeBody,
    message: safeBody,
    type,
    projectId,
    requestId,
    isRead: false,
    read: false,
    createdAt: FieldValue.serverTimestamp(),
  }, { merge: true });
}

async function getAdminUids(db) {
  const [byRole, byFlag] = await Promise.all([
    db.collection('users').where('role', '==', 'admin').limit(25).get(),
    db.collection('users').where('isAdmin', '==', true).limit(25).get(),
  ]);
  const ids = new Set();
  for (const d of byRole.docs) ids.add(d.id);
  for (const d of byFlag.docs) ids.add(d.id);
  return [...ids];
}

async function emitAdminNotifications(db, { title, body, type, projectId = null, requestId = null, dedupeKey = null, excludeUid = null }) {
  try {
    const adminUids = await getAdminUids(db);
    await Promise.all(
      adminUids
        .filter((id) => id && id !== excludeUid)
        .map((adminUid) =>
          emitNotificationSafe(db, {
            recipientUid: adminUid,
            targetRole: 'admin',
            title,
            body,
            type,
            projectId,
            requestId,
            dedupeKey: dedupeKey ? `${dedupeKey}_${adminUid}` : null,
          }),
        ),
    );
  } catch (_) {}
}

// Secondary notification dispatch must NEVER fail an already-committed core mutation
async function emitNotificationSafe(db, payload) {
  try {
    await emitNotification(db, payload);
    return { ok: true };
  } catch (err) {
    await writeAudit(db, {
      action: 'notification_dispatch_failed',
      actorUid: 'system',
      actorRole: 'system',
      projectId: payload && payload.projectId ? payload.projectId : null,
      targetType: 'notification',
      targetId: payload && payload.requestId ? String(payload.requestId) : 'unknown',
      details: {
        type: payload && payload.type ? String(payload.type) : 'unknown',
        errorCode: String(err && err.code ? err.code : 'notify_error').slice(0, 64),
      },
    }).catch(() => {});
    return { ok: false };
  }
}

// 1. Admin creates / updates / publishes / pauses / hides / archives / safely deletes project
async function rpSaveProjectCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  if (!actor.isAdmin) {
    throw new HttpsError('permission-denied', 'إدارة المشاريع السكنية محصورة بالإدارة الرئيسية');
  }
  const d = request.data || {};
  const action = String(d.action || 'upsert').trim();
  const projectId = String(d.projectId || '').trim() || db.collection('rp_projects').doc().id;
  const ref = db.collection('rp_projects').doc(projectId);
  const existingSnap = await ref.get();

  if (action === 'delete') {
    if (!existingSnap.exists) {
      throw new HttpsError('not-found', 'المشروع غير موجود');
    }
    // Block hard delete if reservations, sales, contracts, commissions, or complaints exist
    for (const col of ['rp_reservations', 'rp_sales', 'rp_contracts', 'rp_commissions', 'rp_complaints']) {
      const linked = await db.collection(col).where('projectId', '==', projectId).limit(1).get();
      if (!linked.empty) {
        throw new HttpsError(
          'failed-precondition',
          'لا يمكن الحذف النهائي لوجود حجوزات أو مبيعات أو عقود أو عمولات أو نزاعات مرتبطة؛ استخدم الأرشفة المنطقية'
        );
      }
    }
    await ref.update({
      status: 'archived',
      isVisible: false,
      archivedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    await writeAudit(db, {
      action: 'project_archived_instead_of_hard_delete',
      actorUid: uid,
      actorRole: 'admin',
      projectId,
      targetType: 'project',
      targetId: projectId,
    });
    return { projectId, status: 'archived' };
  }

  const name = String(d.name || (existingSnap.exists ? existingSnap.data().name : '')).trim();
  if (!name) {
    throw new HttpsError('invalid-argument', 'اسم المشروع مطلوب');
  }
  const status = String(d.status || (existingSnap.exists ? existingSnap.data().status : 'draft')).trim();
  if (!PROJECT_STATUSES.includes(status)) {
    throw new HttpsError('invalid-argument', 'حالة المشروع غير صالحة');
  }

  const ownerUid = d.ownerUid !== undefined
    ? (String(d.ownerUid || '').trim() || null)
    : (existingSnap.exists ? existingSnap.data().ownerUid || null : null);
  const managerUid = d.managerUid !== undefined
    ? (String(d.managerUid || '').trim() || null)
    : (existingSnap.exists ? existingSnap.data().managerUid || null : null);

  const description = String(d.description || (existingSnap.exists ? existingSnap.data().description : '')).trim();
  if (detectContactLeakage(description).blocked) {
    throw new HttpsError('failed-precondition', 'لا يجوز تضمين أرقام تواصل أو روابط خارجية في وصف المشروع');
  }
  const faqsList = Array.isArray(d.faqs) ? d.faqs : (existingSnap.exists ? existingSnap.data().faqs || [] : []);
  for (const faq of faqsList) {
    if (detectContactLeakage(`${faq && faq.q ? faq.q : ''} ${faq && faq.a ? faq.a : ''}`).blocked) {
      throw new HttpsError('failed-precondition', 'لا يجوز تضمين بيانات تواصل مباشرة في الأسئلة الشائعة للمشروع');
    }
  }

  const existingData = existingSnap.exists ? (existingSnap.data() || {}) : {};
  const strField = (key, fallback = '') =>
    d[key] !== undefined ? String(d[key] || '').trim() : String(existingData[key] || fallback).trim();
  const numField = (key, fallback = 0) =>
    d[key] !== undefined && Number.isFinite(Number(d[key]))
      ? Number(d[key])
      : (Number.isFinite(Number(existingData[key])) ? Number(existingData[key]) : fallback);

  const payload = {
    projectId,
    name,
    nameEn: strField('nameEn'),
    commercialName: strField('commercialName'),
    shortDescription: strField('shortDescription'),
    city: strField('city', 'الأنبار'),
    district: strField('district'),
    area: strField('area'),
    neighborhood: strField('neighborhood'),
    detailedAddress: strField('detailedAddress'),
    nearestLandmark: strField('nearestLandmark'),
    mapUrl: strField('mapUrl'),
    projectType: strField('projectType', 'residential_complex'),
    description,
    constructionStatus: strField('constructionStatus', 'under_construction'),
    constructionStartYear: strField('constructionStartYear'),
    deliveryDate: strField('deliveryDate'),
    completionPercentage: numField('completionPercentage', 0),
    licenseNumber: strField('licenseNumber'),
    developerName: strField('developerName'),
    developerDescription: strField('developerDescription'),
    contractorName: strField('contractorName'),
    additionalInfo: strField('additionalInfo'),
    totalLandArea: numField('totalLandArea', 0),
    towersCount: numField('towersCount', 0),
    elevatorsInfo: strField('elevatorsInfo'),
    parkingInfo: strField('parkingInfo'),
    generatorsInfo: strField('generatorsInfo'),
    energySystem: strField('energySystem'),
    waterSystem: strField('waterSystem'),
    securitySystems: strField('securitySystems'),
    sharedServices: strField('sharedServices'),
    ownershipTerms: strField('ownershipTerms'),
    maintenanceDetails: strField('maintenanceDetails'),
    startingPrice: numField('startingPrice', 0),
    priceApproved: d.priceApproved === true || (existingData.priceApproved === true && d.priceApproved !== false),
    legalDocsVerified: d.legalDocsVerified === true || (existingData.legalDocsVerified === true && d.legalDocsVerified !== false),
    existingAmenities: Array.isArray(d.existingAmenities) ? d.existingAmenities.map(String) : (existingData.existingAmenities || []),
    plannedAmenities: Array.isArray(d.plannedAmenities) ? d.plannedAmenities.map(String) : (existingData.plannedAmenities || []),
    paymentPlans: Array.isArray(d.paymentPlans) ? d.paymentPlans : (existingData.paymentPlans || []),
    milestones: Array.isArray(d.milestones) ? d.milestones : (existingData.milestones || []),
    faqs: faqsList,
    logoUrl: strField('logoUrl'),
    homeImageUrl: strField('homeImageUrl'),
    coverImageUrl: strField('coverImageUrl'),
    mediaUrls: Array.isArray(d.mediaUrls) ? d.mediaUrls.map(String) : (existingData.mediaUrls || []),
    mediaItems: Array.isArray(d.mediaItems) ? d.mediaItems : (existingData.mediaItems || []),
    videos: Array.isArray(d.videos) ? d.videos : (existingData.videos || []),
    masterPlanUrls: Array.isArray(d.masterPlanUrls) ? d.masterPlanUrls.map(String) : (existingData.masterPlanUrls || []),
    masterPlanType: strField('masterPlanType', 'image'),
    latitude: Number.isFinite(Number(d.latitude)) ? Number(d.latitude) : (existingData.latitude || null),
    longitude: Number.isFinite(Number(d.longitude)) ? Number(d.longitude) : (existingData.longitude || null),
    ownerUid,
    managedByPlatformOnly: !ownerUid,
    managerUid,
    // G61: Residential projects have ZERO booking deposit / payment fees (free on-site viewing appointments only)
    reservationDepositPolicy: null,
    // Optional deferred representative attribution (no automatic payout without commercial policy)
    representativeAttributionCode: d.representativeAttributionCode !== undefined
      ? (String(d.representativeAttributionCode || '').trim() || null)
      : (existingSnap.exists ? existingSnap.data().representativeAttributionCode || null : null),
    status,
    isVisible: status === 'published' && d.isVisible !== false,
    updatedAt: FieldValue.serverTimestamp(),
    updatedBy: uid,
  };
  if (!existingSnap.exists) {
    payload.createdAt = FieldValue.serverTimestamp();
    payload.createdBy = uid;
    payload.totalUnitsCount = 0;
    payload.availableUnitsCount = 0;
  }

  await ref.set(payload, { merge: true });

  // Sync user assignments if owner/manager specified
  if (ownerUid) {
    await db.collection('users').doc(ownerUid).set({
      isResidentialProjectOwner: true,
      ownedResidentialProjectIds: FieldValue.arrayUnion(projectId),
    }, { merge: true });
  }
  if (managerUid) {
    await db.collection('users').doc(managerUid).set({
      canManageResidentialProjects: true,
      assignedResidentialProjectIds: FieldValue.arrayUnion(projectId),
    }, { merge: true });
  }

  await writeAudit(db, {
    action: existingSnap.exists ? 'project_updated' : 'project_created',
    actorUid: uid,
    actorRole: 'admin',
    projectId,
    targetType: 'project',
    targetId: projectId,
    details: { status, ownerUid, managerUid, managedByPlatformOnly: !ownerUid },
  });

  return { projectId, status, ownerUid, managerUid };
}

// 2. Admin assigns / revokes Project Manager or Project Owner preserving UID
async function rpAssignProjectRoleCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  if (!actor.isAdmin) {
    throw new HttpsError('permission-denied', 'تعيين الصلاحيات محصور بالإدارة الرئيسية');
  }
  const d = request.data || {};
  const targetUid = String(d.targetUid || '').trim();
  const role = String(d.role || '').trim(); // 'manager' | 'owner'
  const projectIds = Array.isArray(d.projectIds) ? d.projectIds.map(String).filter(Boolean) : [];
  const enabled = d.enabled !== false;

  if (!targetUid || !['manager', 'owner'].includes(role)) {
    throw new HttpsError('invalid-argument', 'بيانات التعيين غير صالحة');
  }
  const targetRef = db.collection('users').doc(targetUid);
  const targetSnap = await targetRef.get();
  if (!targetSnap.exists) {
    throw new HttpsError('not-found', 'حساب المستخدم المستهدف غير موجود؛ يجب ترقية حساب موجود دون إنشاء UID جديد');
  }

  if (role === 'manager') {
    await targetRef.set({
      canManageResidentialProjects: enabled,
      assignedResidentialProjectIds: enabled ? projectIds : [],
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    for (const pid of projectIds) {
      await db.collection('rp_projects').doc(pid).set({
        managerUid: enabled ? targetUid : null,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }
  } else {
    await targetRef.set({
      isResidentialProjectOwner: enabled,
      ownedResidentialProjectIds: enabled ? projectIds : [],
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    for (const pid of projectIds) {
      await db.collection('rp_projects').doc(pid).set({
        ownerUid: enabled ? targetUid : null,
        managedByPlatformOnly: !enabled,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }
  }

  await writeAudit(db, {
    action: enabled ? `assign_${role}` : `revoke_${role}`,
    actorUid: uid,
    actorRole: 'admin',
    targetType: 'user_role',
    targetId: targetUid,
    details: { role, enabled, projectIds, uidPreserved: true },
  });

  await emitNotification(db, {
    recipientUid: targetUid,
    title: enabled ? 'تم تحديث صلاحيات المشاريع السكنية' : 'تم سحب صلاحية المشاريع السكنية',
    body: enabled
      ? `تم تعيينك كـ ${role === 'manager' ? 'مشرف مشاريع سكنية' : 'مالك مشروع سكني'} عبر منصة عقارات الأنبار.`
      : 'تم تحديث نطاق صلاحياتك في نظام المشاريع السكنية.',
    type: 'rp_role_updated',
    projectId: projectIds[0] || null,
    dedupeKey: `rp_role_${role}_${enabled}_${projectIds.join('_')}_${targetUid}`,
  });

  return { targetUid, role, enabled, projectIds };
}

// 3. Save Building -> Floor -> Unit structure (Admin or assigned Owner; sensitive Owner edits require Admin approval)
async function rpSaveStructureCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  const d = request.data || {};
  const entityType = String(d.entityType || '').trim(); // 'building' | 'floor' | 'unit'
  const projectId = String(d.projectId || '').trim();
  if (!projectId || !['building', 'floor', 'unit'].includes(entityType)) {
    throw new HttpsError('invalid-argument', 'نوع العنصر أو معرف المشروع غير صالح');
  }
  const projectSnap = await db.collection('rp_projects').doc(projectId).get();
  if (!projectSnap.exists) {
    throw new HttpsError('not-found', 'المشروع غير موجود');
  }
  const projectData = projectSnap.data() || {};
  assertOwnerProjectAccess(actor, projectId, projectData);

  const checkConcurrency = (existingData) => {
    if (!existingData || d.expectedUpdatedAtMs === undefined || d.expectedUpdatedAtMs === null) {
      return;
    }
    const expectedMs = Number(d.expectedUpdatedAtMs);
    const currentMs = existingData.updatedAt && typeof existingData.updatedAt.toMillis === 'function'
      ? existingData.updatedAt.toMillis()
      : (Number(existingData.updatedAtMs) || 0);
    if (Number.isFinite(expectedMs) && expectedMs > 0 && currentMs > 0 && currentMs !== expectedMs) {
      throw new HttpsError('aborted', 'تم تعديل السجل من مستخدم آخر؛ يرجى تحديث البيانات والمحاولة مجدداً');
    }
  };

  if (entityType === 'building') {
    const buildingId = String(d.buildingId || '').trim() || db.collection('rp_buildings').doc().id;
    const buildingRef = db.collection('rp_buildings').doc(buildingId);
    const existingBuildingSnap = await buildingRef.get();
    const existingBuilding = existingBuildingSnap.exists ? existingBuildingSnap.data() : null;
    if (existingBuilding && existingBuilding.projectId !== projectId) {
      throw new HttpsError('permission-denied', 'لا يمكن نقل مبنى إلى مشروع آخر');
    }
    checkConcurrency(existingBuilding);
    const name = d.name !== undefined
      ? String(d.name || '').trim()
      : String((existingBuilding && existingBuilding.name) || '').trim();
    if (!name) throw new HttpsError('invalid-argument', 'اسم المبنى مطلوب');
    const floorsCount = d.floorsCount !== undefined
      ? Number(d.floorsCount || 0)
      : Number((existingBuilding && existingBuilding.floorsCount) || 0);
    if (!Number.isFinite(floorsCount) || floorsCount < 0) {
      throw new HttpsError('invalid-argument', 'عدد الطوابق يجب أن يكون رقماً غير سالب');
    }
    const status = d.status !== undefined
      ? String(d.status || 'active').trim()
      : String((existingBuilding && existingBuilding.status) || 'active').trim();
    const bPayload = {
      buildingId,
      projectId,
      name,
      floorsCount,
      status,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (!existingBuilding) {
      bPayload.createdAt = FieldValue.serverTimestamp();
      bPayload.createdBy = uid;
    }
    await buildingRef.set(bPayload, { merge: true });
    await writeAudit(db, { action: existingBuilding ? 'building_updated' : 'building_saved', actorUid: uid, actorRole: actor.isAdmin ? 'admin' : 'owner', projectId, targetType: 'building', targetId: buildingId });
    return { buildingId, projectId, name, floorsCount, status };
  }

  if (entityType === 'floor') {
    const buildingId = String(d.buildingId || '').trim();
    const floorId = String(d.floorId || '').trim() || db.collection('rp_floors').doc().id;
    if (!buildingId) throw new HttpsError('invalid-argument', 'معرف المبنى مطلوب');
    const buildingSnap = await db.collection('rp_buildings').doc(buildingId).get();
    if (!buildingSnap.exists || (buildingSnap.data() || {}).projectId !== projectId) {
      throw new HttpsError('failed-precondition', 'المبنى غير موجود أو لا يتبع المشروع المحدد');
    }
    const floorRef = db.collection('rp_floors').doc(floorId);
    const existingFloorSnap = await floorRef.get();
    const existingFloor = existingFloorSnap.exists ? existingFloorSnap.data() : null;
    if (existingFloor && existingFloor.projectId !== projectId) {
      throw new HttpsError('permission-denied', 'لا يمكن نقل طابق إلى مشروع آخر');
    }
    checkConcurrency(existingFloor);
    const floorNumber = d.floorNumber !== undefined
      ? Number(d.floorNumber)
      : Number((existingFloor && existingFloor.floorNumber) || 0);
    if (!Number.isInteger(floorNumber)) {
      throw new HttpsError('invalid-argument', 'رقم الطابق يجب أن يكون عدداً صحيحاً');
    }
    const dupFloorSnap = await db.collection('rp_floors')
      .where('projectId', '==', projectId)
      .where('buildingId', '==', buildingId)
      .where('floorNumber', '==', floorNumber)
      .limit(2)
      .get();
    if (dupFloorSnap.docs.some((doc) => doc.id !== floorId)) {
      throw new HttpsError('already-exists', 'رقم الطابق مسجل مسبقاً في هذا المبنى؛ يرجى اختيار رقم آخر');
    }
    const label = d.label !== undefined
      ? String(d.label || `الطابق ${floorNumber}`).trim()
      : String((existingFloor && existingFloor.label) || `الطابق ${floorNumber}`).trim();
    const fPayload = {
      floorId,
      projectId,
      buildingId,
      floorNumber,
      label,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (!existingFloor) {
      fPayload.createdAt = FieldValue.serverTimestamp();
      fPayload.createdBy = uid;
    }
    await floorRef.set(fPayload, { merge: true });
    await writeAudit(db, { action: existingFloor ? 'floor_updated' : 'floor_saved', actorUid: uid, actorRole: actor.isAdmin ? 'admin' : 'owner', projectId, targetType: 'floor', targetId: floorId });
    return { floorId, buildingId, projectId, floorNumber, label };
  }

  // Unit
  const unitId = String(d.unitId || '').trim() || db.collection('rp_units').doc().id;
  const buildingId = String(d.buildingId || '').trim();
  const floorId = String(d.floorId || '').trim();
  const unitRef = db.collection('rp_units').doc(unitId);
  const existingUnitSnap = await unitRef.get();
  const existingUnit = existingUnitSnap.exists ? existingUnitSnap.data() : null;
  if (existingUnit && existingUnit.projectId !== projectId) {
    throw new HttpsError('permission-denied', 'لا يمكن نقل وحدة إلى مشروع آخر');
  }
  checkConcurrency(existingUnit);

  const unitNumber = d.unitNumber !== undefined
    ? String(d.unitNumber || '').trim()
    : String((existingUnit && existingUnit.unitNumber) || '').trim();
  const unitType = d.unitType !== undefined
    ? String(d.unitType || 'apartment').trim()
    : String((existingUnit && existingUnit.unitType) || 'apartment').trim();
  if (!buildingId || !floorId || !unitNumber || !UNIT_TYPES.includes(unitType)) {
    throw new HttpsError('invalid-argument', 'بيانات الوحدة غير مكتملة أو نوعها غير صالح');
  }
  const [bCheckSnap, fCheckSnap] = await Promise.all([
    db.collection('rp_buildings').doc(buildingId).get(),
    db.collection('rp_floors').doc(floorId).get(),
  ]);
  if (!bCheckSnap.exists || (bCheckSnap.data() || {}).projectId !== projectId) {
    throw new HttpsError('failed-precondition', 'المبنى غير موجود أو لا يتبع المشروع المحدد');
  }
  if (!fCheckSnap.exists || (fCheckSnap.data() || {}).projectId !== projectId || (fCheckSnap.data() || {}).buildingId !== buildingId) {
    throw new HttpsError('failed-precondition', 'الطابق غير موجود أو لا يتبع المبنى والمشروع المحددين');
  }

  // Owner cannot directly mark unit sold/reserved or alter approved live price without Admin review
  if (!actor.isAdmin && existingUnit && ['reserved', 'under_sale', 'sold'].includes(existingUnit.status)) {
    throw new HttpsError('permission-denied', 'لا يمكن للمالك تعديل وحدة محجوزة أو مباعة');
  }
  const requestedStatus = String(d.status || (existingUnit ? existingUnit.status : 'available')).trim();
  if (!UNIT_STATUSES.includes(requestedStatus)) {
    throw new HttpsError('invalid-argument', 'حالة الوحدة غير صالحة');
  }
  if (!actor.isAdmin && ['reserved', 'under_sale', 'sold'].includes(requestedStatus)) {
    throw new HttpsError('permission-denied', 'تغيير حالة الوحدة إلى محجوزة أو مباعة محصور بالإدارة عبر مسار الوساطة');
  }

  const requestedPrice = d.price !== undefined
    ? Number(d.price || 0)
    : Number((existingUnit && existingUnit.price) || 0);
  const grossAreaVal = d.grossArea !== undefined ? Number(d.grossArea || 0) : Number((existingUnit && existingUnit.grossArea) || 0);
  const netAreaVal = d.netArea !== undefined ? Number(d.netArea || 0) : Number((existingUnit && existingUnit.netArea) || 0);
  const bedroomsVal = d.bedrooms !== undefined ? Number(d.bedrooms || 0) : Number((existingUnit && existingUnit.bedrooms) || 0);
  const bathroomsVal = d.bathrooms !== undefined ? Number(d.bathrooms || 0) : Number((existingUnit && existingUnit.bathrooms) || 0);
  if (
    !Number.isFinite(requestedPrice) || requestedPrice < 0 ||
    !Number.isFinite(grossAreaVal) || grossAreaVal < 0 ||
    !Number.isFinite(netAreaVal) || netAreaVal < 0 ||
    !Number.isFinite(bedroomsVal) || bedroomsVal < 0 ||
    !Number.isFinite(bathroomsVal) || bathroomsVal < 0
  ) {
    throw new HttpsError('invalid-argument', 'يجب أن تكون قيم المساحة والسعر والغرف أرقاماً غير سالبة');
  }
  const needsPriceApproval = !actor.isAdmin && existingUnit && Number(existingUnit.price) !== requestedPrice;
  const unitDescription = d.description !== undefined
    ? String(d.description || '').trim()
    : String((existingUnit && existingUnit.description) || '').trim();
  const unitPaymentPlan = d.paymentPlan !== undefined
    ? String(d.paymentPlan || '').trim()
    : String((existingUnit && existingUnit.paymentPlan) || '').trim();
  const unitOrientation = d.orientation !== undefined
    ? String(d.orientation || '').trim()
    : String((existingUnit && existingUnit.orientation) || '').trim();
  if (detectContactLeakage(`${unitDescription} ${unitPaymentPlan} ${unitOrientation}`).blocked) {
    throw new HttpsError('failed-precondition', 'لا يجوز تضمين أرقام تواصل أو روابط خارجية في بيانات الوحدة');
  }

  const unitPayload = {
    unitId,
    projectId,
    buildingId,
    floorId,
    unitNumber,
    unitType,
    description: unitDescription,
    grossArea: d.grossArea !== undefined ? Number(d.grossArea || 0) : Number((existingUnit && existingUnit.grossArea) || 0),
    netArea: d.netArea !== undefined ? Number(d.netArea || 0) : Number((existingUnit && existingUnit.netArea) || 0),
    bedrooms: d.bedrooms !== undefined ? Number(d.bedrooms || 0) : Number((existingUnit && existingUnit.bedrooms) || 0),
    bathrooms: d.bathrooms !== undefined ? Number(d.bathrooms || 0) : Number((existingUnit && existingUnit.bathrooms) || 0),
    livingRooms: d.livingRooms !== undefined ? Number(d.livingRooms || 1) : Number((existingUnit && existingUnit.livingRooms) || 1),
    kitchens: d.kitchens !== undefined ? Number(d.kitchens || 1) : Number((existingUnit && existingUnit.kitchens) || 1),
    balcony: d.balcony !== undefined ? d.balcony === true : Boolean(existingUnit && existingUnit.balcony === true),
    parking: d.parking !== undefined ? d.parking === true : Boolean(existingUnit && existingUnit.parking === true),
    orientation: unitOrientation,
    floorPlanUrl: d.floorPlanUrl !== undefined ? String(d.floorPlanUrl || '').trim() : String((existingUnit && existingUnit.floorPlanUrl) || '').trim(),
    images: Array.isArray(d.images) ? d.images.map(String) : (existingUnit && Array.isArray(existingUnit.images) ? existingUnit.images.map(String) : []),
    price: needsPriceApproval ? Number(existingUnit.price) : requestedPrice,
    pendingPriceProposal: needsPriceApproval ? requestedPrice : null,
    pendingApproval: needsPriceApproval || (!actor.isAdmin && !existingUnit),
    paymentPlan: unitPaymentPlan,
    deliveryDate: d.deliveryDate !== undefined ? String(d.deliveryDate || '').trim() : String((existingUnit && existingUnit.deliveryDate) || '').trim(),
    status: existingUnit ? (actor.isAdmin ? requestedStatus : existingUnit.status) : (actor.isAdmin ? requestedStatus : 'unlisted'),
    updatedAt: FieldValue.serverTimestamp(),
  };
  if (!existingUnit) {
    unitPayload.createdAt = FieldValue.serverTimestamp();
    unitPayload.createdBy = uid;
  }
  const makeUnitLockId = (pId, bId, num) =>
    `ulock_${crypto.createHash('sha256').update(`${pId}::${bId}::${String(num || '').trim().toLowerCase()}`).digest('hex').slice(0, 24)}`;

  const newLockId = makeUnitLockId(projectId, buildingId, unitNumber);
  const newLockRef = db.collection('rp_unit_number_locks').doc(newLockId);
  const oldLockId = existingUnit && existingUnit.unitNumber && existingUnit.buildingId
    ? makeUnitLockId(projectId, existingUnit.buildingId, existingUnit.unitNumber)
    : null;
  const oldLockRef = oldLockId && oldLockId !== newLockId
    ? db.collection('rp_unit_number_locks').doc(oldLockId)
    : null;

  await db.runTransaction(async (tx) => {
    const dupQuery = db.collection('rp_units')
      .where('projectId', '==', projectId)
      .where('buildingId', '==', buildingId)
      .where('unitNumber', '==', unitNumber)
      .limit(2);
    const reads = [tx.get(newLockRef), tx.get(dupQuery)];
    if (oldLockRef) reads.push(tx.get(oldLockRef));
    const [newLockSnap, dupSnap, oldLockSnap] = await Promise.all(reads);

    if (newLockSnap.exists && newLockSnap.data().unitId !== unitId) {
      throw new HttpsError('already-exists', 'رقم الوحدة مستخدم مسبقاً في هذا المبنى؛ يرجى اختيار رقم وحدة فريد');
    }
    const legacyDup = dupSnap.docs.find((doc) => doc.id !== unitId);
    if (legacyDup) {
      throw new HttpsError('already-exists', 'رقم الوحدة مستخدم مسبقاً في هذا المبنى؛ يرجى اختيار رقم وحدة فريد');
    }

    if (oldLockRef && oldLockSnap && oldLockSnap.exists && oldLockSnap.data().unitId === unitId) {
      tx.delete(oldLockRef);
    }
    tx.set(newLockRef, {
      projectId,
      buildingId,
      unitId,
      unitNumber,
      normalizedUnitNumber: unitNumber.toLowerCase(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.set(unitRef, unitPayload, { merge: true });
  });

  await writeAudit(db, {
    action: existingUnit ? 'unit_updated' : 'unit_created',
    actorUid: uid,
    actorRole: actor.isAdmin ? 'admin' : 'owner',
    projectId,
    targetType: 'unit',
    targetId: unitId,
    details: { needsPriceApproval, status: unitPayload.status },
  });

  return { unitId, projectId, status: unitPayload.status, pendingApproval: unitPayload.pendingApproval };
}

// 4. Customer submits Mediation Request (Strict PII Isolation into rp_customers_private)
async function rpSubmitMediationRequestCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  const d = request.data || {};
  const projectId = String(d.projectId || '').trim();
  const unitId = String(d.unitId || '').trim() || null;
  const requestType = String(d.requestType || 'inquiry').trim();
  const customerName = String(d.customerName || actor.name || '').trim();
  const customerPhone = String(d.customerPhone || '').trim();

  if (!projectId || !REQUEST_TYPES.includes(requestType) || !customerName || !customerPhone) {
    throw new HttpsError('invalid-argument', 'يرجى إكمال بيانات الطلب المطلوبة');
  }
  const projectSnap = await db.collection('rp_projects').doc(projectId).get();
  if (!projectSnap.exists || projectSnap.data().status !== 'published') {
    throw new HttpsError('failed-precondition', 'المشروع غير متاح للطلبات حالياً');
  }
  const project = projectSnap.data();

  if (unitId) {
    const unitSnap = await db.collection('rp_units').doc(unitId).get();
    if (!unitSnap.exists || unitSnap.data().projectId !== projectId) {
      throw new HttpsError('not-found', 'الوحدة غير موجودة في هذا المشروع');
    }
    if (['sold', 'unlisted', 'paused'].includes(unitSnap.data().status)) {
      throw new HttpsError('failed-precondition', 'الوحدة غير متاحة حالياً');
    }
  }

  const requestId = db.collection('rp_requests').doc().id;
  const requestCode = `RP-${Date.now().toString(36).toUpperCase()}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`;
  const customerAlias = `عميل #${requestCode.slice(-4)}`;

  const batch = db.batch();
  // Main mediation request (NO raw customer phone/email/name exposed to Owner!)
  batch.set(db.collection('rp_requests').doc(requestId), {
    requestId,
    requestCode,
    customerUid: uid,
    customerAlias,
    projectId,
    projectName: project.name || '',
    unitId,
    ownerUid: project.ownerUid || null,
    assignedManagerUid: project.managerUid || null,
    requestType,
    budget: Number(d.budget || 0),
    paymentMethod: String(d.paymentMethod || 'cash').trim(),
    status: 'new',
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });

  // Strictly isolated customer PII document (Admin + assigned Manager ONLY; ZERO Owner access)
  batch.set(db.collection('rp_customers_private').doc(requestId), {
    requestId,
    requestCode,
    projectId,
    assignedManagerUid: project.managerUid || null,
    customerUid: uid,
    customerName,
    customerPhone,
    preferredContactTime: String(d.preferredContactTime || '').trim(),
    notes: String(d.notes || '').trim(),
    createdAt: FieldValue.serverTimestamp(),
  });

  await batch.commit();

  // Notify Admin(s), assigned Manager, Owner (sanitized — ZERO customer PII), and Customer
  await emitAdminNotifications(db, {
    title: 'طلب جديد على مشروع سكني',
    body: `تم استلام طلب وساطة جديد (${requestCode}) على مشروع ${project.name}`,
    type: 'rp_new_request',
    projectId,
    requestId,
    dedupeKey: `rp_req_admin_${requestId}`,
    excludeUid: uid,
  });
  if (project.managerUid) {
    await emitNotificationSafe(db, {
      recipientUid: project.managerUid,
      targetRole: 'manager',
      title: 'طلب وساطة جديد لمشروع سكني',
      body: `تم استلام طلب جديد (${requestCode}) على مشروع ${project.name}`,
      type: 'rp_new_request',
      projectId,
      requestId,
      dedupeKey: `rp_req_mgr_${requestId}_${project.managerUid}`,
    });
  }
  if (project.ownerUid) {
    await emitNotificationSafe(db, {
      recipientUid: project.ownerUid,
      targetRole: 'owner',
      title: 'طلب جديد على مشروعك عبر المنصة',
      body: `ورد طلب وساطة جديد (${requestCode}) على مشروعك ${project.name} وتتم متابعته عبر عقارات الأنبار.`,
      type: 'rp_owner_request_notice',
      projectId,
      requestId,
      dedupeKey: `rp_req_owner_${requestId}_${project.ownerUid}`,
    });
  }
  await emitNotificationSafe(db, {
    recipientUid: uid,
    targetRole: 'customer',
    title: 'تم استلام طلبك بنجاح',
    body: `رقم طلبك هو ${requestCode} وسيتواصل معك فريق عقارات الأنبار قريباً.`,
    type: 'rp_request_confirmed',
    projectId,
    requestId,
    dedupeKey: `rp_req_cust_${requestId}_${uid}`,
  });

  await writeAudit(db, {
    action: 'mediation_request_created',
    actorUid: uid,
    actorRole: 'customer',
    projectId,
    targetType: 'request',
    targetId: requestId,
    details: { requestCode, requestType, unitId },
  });

  return { requestId, requestCode, status: 'new' };
}

// 5. Dual-Channel Mediation Messaging with Anti-Contact-Leakage Guard
async function rpSendMediationMessageCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  const d = request.data || {};
  const requestId = String(d.requestId || '').trim();
  const channel = String(d.channel || '').trim(); // 'customer' | 'owner'
  const text = String(d.text || '').trim();
  const attachmentName = String(d.attachmentName || '').trim();
  const attachmentPath = String(d.attachmentPath || '').trim();
  const isInternalNote = d.isInternalNote === true;
  const rawEventType = String(d.eventType || 'message').trim();
  const eventType = ['message', 'status_update', 'document_request', 'appointment'].includes(rawEventType)
    ? rawEventType
    : 'message';
  const clientEventId = String(d.clientEventId || '').trim().slice(0, 80);

  if (!requestId || !['customer', 'owner'].includes(channel) || (!text && !attachmentPath)) {
    throw new HttpsError('invalid-argument', 'بيانات الرسالة غير مكتملة');
  }

  const reqSnap = await db.collection('rp_requests').doc(requestId).get();
  if (!reqSnap.exists) throw new HttpsError('not-found', 'الطلب غير موجود');
  const reqData = reqSnap.data();

  let senderRole = 'customer';
  if (actor.isAdmin) {
    senderRole = 'admin';
  } else if (actor.isManager && actor.assignedProjectIds.includes(reqData.projectId)) {
    senderRole = 'manager';
  } else if (actor.isOwner && (reqData.ownerUid === uid || actor.ownedProjectIds.includes(reqData.projectId))) {
    senderRole = 'owner';
    if (channel !== 'owner' || isInternalNote) {
      throw new HttpsError('permission-denied', 'المالك يتواصل حصراً مع الإدارة والمشرف عبر قناة المالك');
    }
  } else if (reqData.customerUid === uid) {
    senderRole = 'customer';
    if (channel !== 'customer' || isInternalNote) {
      throw new HttpsError('permission-denied', 'العميل يتواصل حصراً مع المنصة عبر قناة العميل');
    }
  } else {
    throw new HttpsError('permission-denied', 'غير مصرح لك بالمراسلة على هذا الطلب');
  }

  // Strictly role-sanitized sender label (NEVER exposes phone/email/personal PII)
  const senderNameMap = {
    admin: 'إدارة عقارات الأنبار',
    manager: 'مشرف المشروع',
    owner: 'مالك المشروع',
    customer: 'العميل',
  };
  const senderName = senderNameMap[senderRole] || 'المنصة';

  // Idempotent deduplication when clientEventId is supplied
  const deterministicId = clientEventId
    ? `msg_${crypto.createHash('sha256').update(`${requestId}::${channel}::${uid}::${clientEventId}`).digest('hex').slice(0, 24)}`
    : null;
  if (deterministicId) {
    const existingMsgSnap = await db.collection('rp_messages').doc(deterministicId).get();
    if (existingMsgSnap.exists) {
      const ex = existingMsgSnap.data() || {};
      return {
        messageId: deterministicId,
        moderationStatus: ex.moderationStatus || 'approved',
        deduplicated: true,
      };
    }
  }

  // Multi-layer anti-contact-leakage check (non-internal messages)
  const leakCheck = isInternalNote ? { blocked: false, reasons: [] } : detectContactLeakage(text, attachmentName);
  if (leakCheck.blocked && (senderRole === 'customer' || senderRole === 'owner')) {
    // Log blocked attempt for admin review without forwarding to opposite party
    const msgId = deterministicId || db.collection('rp_messages').doc().id;
    await db.collection('rp_messages').doc(msgId).set({
      messageId: msgId,
      requestId,
      requestCode: reqData.requestCode || '',
      projectId: reqData.projectId,
      unitId: reqData.unitId || null,
      channel,
      senderUid: uid,
      senderRole,
      senderName,
      eventType,
      text: '[محتوى محجوب لاحتوائه على بيانات تواصل مخالفة لسياسة الوساطة]',
      flaggedRawTextForAdminOnly: text,
      attachmentName: attachmentName || null,
      attachmentPath: attachmentPath || null,
      isInternalNote: false,
      moderationStatus: 'pending_review',
      deliveryStatus: 'blocked',
      contactLeakDetected: true,
      leakReasons: leakCheck.reasons,
      createdAt: FieldValue.serverTimestamp(),
    });
    await writeAudit(db, {
      action: 'contact_leakage_blocked',
      actorUid: uid,
      actorRole: senderRole,
      projectId: reqData.projectId,
      targetType: 'message',
      targetId: msgId,
      details: { reasons: leakCheck.reasons },
    });
    throw new HttpsError(
      'failed-precondition',
      'يُمنع مشاركة أرقام الهواتف أو البريد أو روابط التواصل المباشر؛ تتم جميع المفاوضات حصراً عبر منصة عقارات الأنبار'
    );
  }

  const messageId = deterministicId || db.collection('rp_messages').doc().id;
  const modStatus = attachmentPath && (senderRole === 'customer' || senderRole === 'owner') ? 'pending_review' : 'approved';
  await db.collection('rp_messages').doc(messageId).set({
    messageId,
    requestId,
    requestCode: reqData.requestCode || '',
    projectId: reqData.projectId,
    unitId: reqData.unitId || null,
    channel,
    senderUid: uid,
    senderRole,
    senderName,
    eventType,
    text,
    attachmentName: attachmentName || null,
    attachmentPath: attachmentPath || null,
    isInternalNote,
    moderationStatus: modStatus,
    deliveryStatus: modStatus === 'approved' ? 'delivered' : 'pending_review',
    contactLeakDetected: leakCheck.blocked,
    leakReasons: leakCheck.reasons,
    createdAt: FieldValue.serverTimestamp(),
  });

  if (!isInternalNote) {
    const notifyTargets = new Set();
    if (senderRole === 'customer' || senderRole === 'owner') {
      if (reqData.assignedManagerUid) notifyTargets.add(String(reqData.assignedManagerUid));
      // Also notify active platform admins so no mediation message is missed when no manager is assigned
      const adminsSnap = await db.collection('users').where('isAdmin', '==', true).limit(50).get();
      for (const aDoc of adminsSnap.docs) {
        if ((aDoc.data() || {}).isBlocked !== true) notifyTargets.add(aDoc.id);
      }
    } else if (channel === 'customer') {
      if (reqData.customerUid) notifyTargets.add(String(reqData.customerUid));
    } else if (channel === 'owner') {
      if (reqData.ownerUid) notifyTargets.add(String(reqData.ownerUid));
    }
    notifyTargets.delete(uid);
    for (const notifyTarget of notifyTargets) {
      await emitNotification(db, {
        recipientUid: notifyTarget,
        title: 'رسالة جديدة في مركز الوساطة',
        body: `لديك رسالة جديدة على الطلب ${reqData.requestCode || requestId} عبر منصة عقارات الأنبار.`,
        type: 'rp_mediation_message',
        projectId: reqData.projectId,
        requestId,
        dedupeKey: `rp_msg_${messageId}_${notifyTarget}`,
      });
    }
  }

  return { messageId, moderationStatus: modStatus, deduplicated: false };
}

// 6. Offers management (Owner submits -> Manager/Admin reviews & forwards sanitized offer)
async function rpManageOfferCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  const d = request.data || {};
  const requestId = String(d.requestId || '').trim();
  const action = String(d.action || 'create').trim(); // 'create' | 'forward' | 'respond'
  if (!requestId) throw new HttpsError('invalid-argument', 'معرف الطلب مطلوب');

  const reqSnap = await db.collection('rp_requests').doc(requestId).get();
  if (!reqSnap.exists) throw new HttpsError('not-found', 'الطلب غير موجود');
  const reqData = reqSnap.data();

  if (action === 'create') {
    const isAllowed =
      actor.isAdmin ||
      (actor.isManager && actor.assignedProjectIds.includes(reqData.projectId)) ||
      (actor.isOwner && (reqData.ownerUid === uid || actor.ownedProjectIds.includes(reqData.projectId)));
    if (!isAllowed) throw new HttpsError('permission-denied', 'غير مصرح لك بتقديم عرض سعر');

    const terms = String(d.terms || '').trim();
    const paymentPlan = String(d.paymentPlan || '').trim();
    const leak = detectContactLeakage(`${terms} ${paymentPlan}`);
    if (leak.blocked) {
      throw new HttpsError('failed-precondition', 'لا يجوز تضمين بيانات تواصل داخل عرض السعر');
    }
    const offeredPrice = Number(d.offeredPrice || 0);
    if (!Number.isFinite(offeredPrice) || offeredPrice <= 0) {
      throw new HttpsError('invalid-argument', 'سعر العرض غير صالح');
    }
    const offerId = db.collection('rp_offers').doc().id;
    await db.collection('rp_offers').doc(offerId).set({
      offerId,
      requestId,
      projectId: reqData.projectId,
      unitId: reqData.unitId || null,
      createdByUid: uid,
      createdByRole: actor.isAdmin ? 'admin' : (actor.isManager ? 'manager' : 'owner'),
      offeredPrice,
      paymentPlan,
      terms,
      status: actor.isAdmin || actor.isManager ? 'approved_for_forward' : 'submitted',
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { offerId, status: actor.isAdmin || actor.isManager ? 'approved_for_forward' : 'submitted' };
  }

  const offerId = String(d.offerId || '').trim();
  if (!offerId) throw new HttpsError('invalid-argument', 'معرف العرض مطلوب');
  const offerRef = db.collection('rp_offers').doc(offerId);
  const offerSnap = await offerRef.get();
  if (!offerSnap.exists) throw new HttpsError('not-found', 'العرض غير موجود');

  if (action === 'forward') {
    assertManagerProjectAccess(actor, reqData.projectId);
    await offerRef.update({ status: 'forwarded', forwardedByUid: uid, updatedAt: FieldValue.serverTimestamp() });
    await emitNotification(db, {
      recipientUid: reqData.customerUid,
      title: 'عرض سعر جديد لطلبك',
      body: `تم إرسال عرض سعر محدث على الطلب ${reqData.requestCode}`,
      type: 'rp_offer_forwarded',
      projectId: reqData.projectId,
      requestId,
      dedupeKey: `rp_offer_fwd_${offerId}_${reqData.customerUid}`,
    });
    return { offerId, status: 'forwarded' };
  }

  if (action === 'respond') {
    const decision = String(d.decision || '').trim(); // 'accepted' | 'rejected' | 'countered'
    const responseNote = String(d.responseNote || '').trim();
    if (!['accepted', 'rejected', 'countered'].includes(decision)) {
      throw new HttpsError('invalid-argument', 'قرار الرد على العرض غير صالح');
    }
    const isCustomer = reqData.customerUid === uid;
    const isOwner = actor.isOwner && (reqData.ownerUid === uid || actor.ownedProjectIds.includes(reqData.projectId));
    if (!actor.isAdmin && !isCustomer && !isOwner) {
      throw new HttpsError('permission-denied', 'غير مصرح لك بالرد على هذا العرض');
    }
    if (detectContactLeakage(responseNote).blocked) {
      throw new HttpsError('failed-precondition', 'لا يجوز تضمين بيانات تواصل داخل الرد على العرض');
    }
    await offerRef.update({
      status: decision,
      responseNote,
      respondedByUid: uid,
      updatedAt: FieldValue.serverTimestamp(),
    });
    if (reqData.assignedManagerUid) {
      await emitNotification(db, {
        recipientUid: reqData.assignedManagerUid,
        title: 'تم الرد على عرض السعر',
        body: `تم تسجيل رد (${decision}) على عرض السعر الخاص بالطلب ${reqData.requestCode || requestId}.`,
        type: 'rp_offer_responded',
        projectId: reqData.projectId,
        requestId,
        dedupeKey: `rp_offer_resp_${offerId}_${decision}_${reqData.assignedManagerUid}`,
      });
    }
    return { offerId, status: decision };
  }

  throw new HttpsError('invalid-argument', 'إجراء عرض السعر غير مدعوم');
}

// 7. Atomic Unit Reservation (Prevents double-booking / concurrent race + Idempotency)
async function rpManageReservationCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  const d = request.data || {};
  const action = String(d.action || '').trim(); // 'create' | 'admin_approve' | 'admin_reject' | 'cancel' | 'expire'

  if (action === 'create') {
    const projectId = String(d.projectId || '').trim();
    const unitId = String(d.unitId || '').trim();
    const requestId = String(d.requestId || '').trim();
    const idempotencyKey = String(d.idempotencyKey || `${requestId}_${unitId}`).trim();
    if (!projectId || !unitId || !requestId) {
      throw new HttpsError('invalid-argument', 'بيانات الحجز غير مكتملة');
    }
    assertManagerProjectAccess(actor, projectId);

    const reservationId = `res_${crypto.createHash('sha256').update(idempotencyKey).digest('hex').slice(0, 20)}`;
    const resRef = db.collection('rp_reservations').doc(reservationId);
    const unitRef = db.collection('rp_units').doc(unitId);
    const projectRef = db.collection('rp_projects').doc(projectId);
    const reqRef = db.collection('rp_requests').doc(requestId);

    const result = await db.runTransaction(async (tx) => {
      const [existingRes, unitSnap, projectSnap, reqSnap] = await Promise.all([
        tx.get(resRef),
        tx.get(unitRef),
        tx.get(projectRef),
        tx.get(reqRef),
      ]);
      if (existingRes.exists) {
        return { reservationId, status: existingRes.data().status, idempotent: true };
      }
      if (!projectSnap.exists) {
        throw new HttpsError('not-found', 'المشروع غير موجود');
      }
      if (!reqSnap.exists || reqSnap.data().projectId !== projectId) {
        throw new HttpsError('not-found', 'طلب الوساطة غير مرتبط بهذا المشروع');
      }
      if (!unitSnap.exists || unitSnap.data().projectId !== projectId) {
        throw new HttpsError('not-found', 'الوحدة غير موجودة');
      }
      const unit = unitSnap.data();
      if (!canUnitTransitionToReserved(unit.status)) {
        throw new HttpsError('failed-precondition', 'الوحدة غير متاحة للحجز (محجوزة أو مباعة بالفعل)');
      }
      const holdHours = Math.max(1, Math.min(168, Number(d.holdHours || 48)));
      const expiresAtMs = Date.now() + holdHours * 3600 * 1000;
      const requestedDeposit = Number(d.depositAmount || 0);
      if (requestedDeposit > 0) {
        throw new HttpsError(
          'failed-precondition',
          'لا يوجد عربون أو رسوم مالية في نظام المشاريع السكنية؛ طلبات المعاينة واللقاء مجانية بالكامل'
        );
      }
      const depositAmount = 0;

      tx.set(resRef, {
        reservationId,
        idempotencyKey,
        projectId,
        unitId,
        requestId,
        preparedByUid: uid,
        status: 'pending_admin_approval',
        depositAmount,
        expiresAtMs,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(unitRef, {
        status: 'pending_reservation_approval',
        activeReservationId: reservationId,
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { reservationId, status: 'pending_admin_approval', depositAmount, idempotent: false };
    });

    await writeAudit(db, {
      action: 'reservation_prepared',
      actorUid: uid,
      actorRole: actor.isAdmin ? 'admin' : 'manager',
      projectId,
      targetType: 'reservation',
      targetId: reservationId,
      details: { unitId, idempotent: result.idempotent },
    });
    return result;
  }

  const reservationId = String(d.reservationId || '').trim();
  if (!reservationId) throw new HttpsError('invalid-argument', 'معرف الحجز مطلوب');
  const resRef = db.collection('rp_reservations').doc(reservationId);

  if (action === 'admin_approve' || action === 'admin_reject') {
    if (!actor.isAdmin) {
      throw new HttpsError('permission-denied', 'اعتماد أو رفض الحجز النهائي محصور بالإدارة الرئيسية');
    }
    const reason = String(d.reason || '').trim();
    if (action === 'admin_reject' && !reason) {
      throw new HttpsError('invalid-argument', 'سبب الرفض إلزامي');
    }
    const out = await db.runTransaction(async (tx) => {
      const resSnap = await tx.get(resRef);
      if (!resSnap.exists) throw new HttpsError('not-found', 'الحجز غير موجود');
      const r = resSnap.data();
      if (r.status !== 'pending_admin_approval') {
        throw new HttpsError('failed-precondition', 'لا يمكن إعادة اعتماد أو رفض حجز تمت معالجته مسبقاً');
      }
      const unitRef = db.collection('rp_units').doc(r.unitId);
      if (action === 'admin_approve') {
        tx.update(resRef, { status: 'approved', approvedByAdminUid: uid, updatedAt: FieldValue.serverTimestamp() });
        tx.update(unitRef, { status: 'reserved', updatedAt: FieldValue.serverTimestamp() });
        return { reservationId, status: 'approved', projectId: r.projectId };
      } else {
        tx.update(resRef, { status: 'rejected', rejectedByAdminUid: uid, rejectionReason: reason, updatedAt: FieldValue.serverTimestamp() });
        tx.update(unitRef, { status: 'available', activeReservationId: null, updatedAt: FieldValue.serverTimestamp() });
        return { reservationId, status: 'rejected', projectId: r.projectId };
      }
    });
    await writeAudit(db, { action: `reservation_${out.status}`, actorUid: uid, actorRole: 'admin', projectId: out.projectId, targetType: 'reservation', targetId: reservationId });
    return out;
  }

  if (action === 'cancel' || action === 'expire') {
    const out = await db.runTransaction(async (tx) => {
      const resSnap = await tx.get(resRef);
      if (!resSnap.exists) throw new HttpsError('not-found', 'الحجز غير موجود');
      const r = resSnap.data();
      if (!actor.isAdmin) assertManagerProjectAccess(actor, r.projectId);
      if (['cancelled', 'expired', 'converted_to_sale'].includes(r.status)) {
        throw new HttpsError('failed-precondition', 'الحجز مغلق بالفعل');
      }
      const unitRef = db.collection('rp_units').doc(r.unitId);
      const unitSnap = await tx.get(unitRef);
      if (unitSnap.exists && unitSnap.data().status === 'sold') {
        throw new HttpsError('failed-precondition', 'لا يمكن إلغاء أو إنهاء حجز لوحدة مباعة بالفعل');
      }
      const nextStatus = action === 'expire' ? 'expired' : 'cancelled';
      tx.update(resRef, { status: nextStatus, updatedAt: FieldValue.serverTimestamp() });
      tx.update(unitRef, { status: 'available', activeReservationId: null, updatedAt: FieldValue.serverTimestamp() });
      return { reservationId, status: nextStatus, projectId: r.projectId };
    });
    await writeAudit(db, { action: `reservation_${out.status}`, actorUid: uid, actorRole: actor.isAdmin ? 'admin' : 'manager', projectId: out.projectId, targetType: 'reservation', targetId: reservationId });
    return out;
  }

  throw new HttpsError('invalid-argument', 'إجراء الحجز غير صالح');
}

// 8. Atomic Sale & Commission Engine (Manager prepares; ONLY Admin approves sale & manages commissions)
async function rpManageSaleAndCommissionCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  const d = request.data || {};
  const action = String(d.action || '').trim();

  // Admin-only commission agreement CRUD
  if (action === 'save_agreement') {
    if (!actor.isAdmin) {
      throw new HttpsError('permission-denied', 'إدارة اتفاقيات العمولات محصورة بالإدارة الرئيسية');
    }
    const agreementId = String(d.agreementId || '').trim() || db.collection('rp_commission_agreements').doc().id;
    const projectId = String(d.projectId || '').trim();
    if (!projectId) throw new HttpsError('invalid-argument', 'معرف المشروع مطلوب');
    const commissionType = String(d.commissionType || 'percentage').trim();
    if (!['percentage', 'fixed', 'tiered'].includes(commissionType)) {
      throw new HttpsError('invalid-argument', 'نوع العمولة غير صالح');
    }
    const agRef = db.collection('rp_commission_agreements').doc(agreementId);
    const existingAg = await agRef.get();
    if (existingAg.exists) {
      const linkedComm = await db.collection('rp_commissions').where('agreementId', '==', agreementId).limit(1).get();
      if (!linkedComm.empty && !String(d.overrideReason || '').trim()) {
        throw new HttpsError(
          'failed-precondition',
          'الاتفاقية مرتبطة بصفقة معتمدة؛ يتطلب تعديلها ذكر سبب إداري موثق (overrideReason)'
        );
      }
    }
    const agreementDoc = {
      agreementId,
      projectId,
      ownerUid: d.ownerUid ? String(d.ownerUid).trim() : null,
      scopeType: String(d.scopeType || 'project'),
      unitType: d.unitType ? String(d.unitType).trim() : null,
      commissionType,
      ratePercent: commissionType === 'percentage' ? Number(d.ratePercent || 0) : null,
      fixedAmount: commissionType === 'fixed' ? Number(d.fixedAmount || 0) : null,
      tiers: commissionType === 'tiered' && Array.isArray(d.tiers) ? d.tiers : null,
      discountAmount: Number(d.discountAmount || 0),
      isWaived: d.isWaived === true,
      dueCondition: String(d.dueCondition || 'on_sale_completion'),
      approvedByAdminUid: uid,
      updatedAt: FieldValue.serverTimestamp(),
    };
    // Dry-run validate agreement formula before persisting
    try {
      calculateProjectCommission(100000000, agreementDoc);
    } catch (err) {
      throw new HttpsError('invalid-argument', `معادلة اتفاقية العمولة غير صالحة: ${err.message}`);
    }
    await agRef.set(agreementDoc, { merge: true });
    await writeAudit(db, {
      action: 'commission_agreement_saved',
      actorUid: uid,
      actorRole: 'admin',
      projectId,
      targetType: 'commission_agreement',
      targetId: agreementId,
      details: { commissionType, overrideReason: d.overrideReason ? String(d.overrideReason).trim() : null },
    });
    return { agreementId, projectId, commissionType };
  }

  // Manager or Admin prepares sale deal file (never marks sold until Admin approves!)
  if (action === 'prepare_sale') {
    const projectId = String(d.projectId || '').trim();
    const unitId = String(d.unitId || '').trim();
    const requestId = String(d.requestId || '').trim();
    const agreedPrice = Number(d.agreedPrice || 0);
    const idempotencyKey = String(d.idempotencyKey || `sale_${requestId}_${unitId}`).trim();
    if (!projectId || !unitId || !requestId || !Number.isFinite(agreedPrice) || agreedPrice <= 0) {
      throw new HttpsError('invalid-argument', 'بيانات الصفقة غير مكتملة');
    }
    assertManagerProjectAccess(actor, projectId);

    const saleId = `sale_${crypto.createHash('sha256').update(idempotencyKey).digest('hex').slice(0, 20)}`;
    const saleRef = db.collection('rp_sales').doc(saleId);
    const unitRef = db.collection('rp_units').doc(unitId);

    const res = await db.runTransaction(async (tx) => {
      const [sSnap, uSnap] = await Promise.all([tx.get(saleRef), tx.get(unitRef)]);
      if (sSnap.exists) return { saleId, status: sSnap.data().status, idempotent: true };
      if (!uSnap.exists || uSnap.data().projectId !== projectId) {
        throw new HttpsError('not-found', 'الوحدة غير موجودة');
      }
      if (!canUnitTransitionToSold(uSnap.data().status)) {
        throw new HttpsError('failed-precondition', 'الوحدة غير مؤهلة للبيع (مباعة أو موقوفة)');
      }
      tx.set(saleRef, {
        saleId,
        idempotencyKey,
        projectId,
        unitId,
        requestId,
        reservationId: d.reservationId ? String(d.reservationId) : null,
        agreedPrice,
        paymentMethod: String(d.paymentMethod || 'cash'),
        terms: String(d.terms || '').trim(),
        preparedByUid: uid,
        status: 'pending_admin_approval',
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(unitRef, { status: 'under_sale', activeSaleId: saleId, updatedAt: FieldValue.serverTimestamp() });
      return { saleId, status: 'pending_admin_approval', idempotent: false };
    });

    await writeAudit(db, { action: 'sale_prepared', actorUid: uid, actorRole: actor.isAdmin ? 'admin' : 'manager', projectId, targetType: 'sale', targetId: saleId });
    if (!res.idempotent) {
      await emitAdminNotifications(db, {
        title: 'ملف بيع بانتظار اعتماد الإدارة',
        body: `تم تجهيز ملف البيع (${saleId}) على المشروع وهو بانتظار المراجعة والاعتماد النهائي.`,
        type: 'rp_sale_pending_approval',
        projectId,
        requestId,
        dedupeKey: `rp_sale_prep_admin_${saleId}`,
        excludeUid: uid,
      });
    }
    return res;
  }

  // ONLY Admin approves & completes sale and generates due commission strictly from approved agreement
  if (action === 'admin_complete_sale') {
    if (!actor.isAdmin) {
      throw new HttpsError('permission-denied', 'اعتماد وإتمام البيع النهائي محصور بالإدارة الرئيسية فقط');
    }
    const saleId = String(d.saleId || '').trim();
    const agreementId = String(d.agreementId || '').trim();
    if (!saleId || !agreementId) {
      throw new HttpsError('invalid-argument', 'معرف الصفقة واتفاقية العمولة مطلوبان');
    }
    const saleRef = db.collection('rp_sales').doc(saleId);
    const agreementRef = db.collection('rp_commission_agreements').doc(agreementId);

    const out = await db.runTransaction(async (tx) => {
      const [saleSnap, agSnap] = await Promise.all([tx.get(saleRef), tx.get(agreementRef)]);
      if (!saleSnap.exists) throw new HttpsError('not-found', 'الصفقة غير موجودة');
      if (!agSnap.exists) throw new HttpsError('failed-precondition', 'اتفاقية العمولة غير موجودة');
      const sale = saleSnap.data();
      const agreement = agSnap.data();
      if (agreement.projectId !== sale.projectId) {
        throw new HttpsError('failed-precondition', 'اتفاقية العمولة لا تتبع لهذا المشروع');
      }
      if (sale.status === 'completed') {
        throw new HttpsError('failed-precondition', 'تم إتمام هذه الصفقة مسبقاً');
      }
      const unitRef = db.collection('rp_units').doc(sale.unitId);
      const projectRef = db.collection('rp_projects').doc(sale.projectId);
      const [unitSnap, projectSnap] = await Promise.all([tx.get(unitRef), tx.get(projectRef)]);
      if (!unitSnap.exists || unitSnap.data().status === 'sold') {
        throw new HttpsError('failed-precondition', 'الوحدة مباعة بالفعل (منع البيع المزدوج)');
      }
      const ownerUid = (projectSnap.exists && projectSnap.data().ownerUid) || agreement.ownerUid || null;

      const calc = calculateProjectCommission(sale.agreedPrice, agreement);
      const commissionId = `comm_${saleId}`;
      tx.update(saleRef, {
        status: 'completed',
        approvedByAdminUid: uid,
        completedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(unitRef, { status: 'sold', soldSaleId: saleId, updatedAt: FieldValue.serverTimestamp() });
      if (sale.reservationId) {
        tx.update(db.collection('rp_reservations').doc(sale.reservationId), { status: 'converted_to_sale', updatedAt: FieldValue.serverTimestamp() });
      }
      tx.set(db.collection('rp_commissions').doc(commissionId), {
        commissionId,
        saleId,
        projectId: sale.projectId,
        ownerUid,
        unitId: sale.unitId,
        agreementId,
        agreedPrice: sale.agreedPrice,
        grossAmount: calc.grossAmount,
        discountAmount: calc.discountAmount,
        netAmount: calc.netAmount,
        waived: calc.waived,
        status: calc.waived ? 'cancelled' : 'due',
        approvedByAdminUid: uid,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { saleId, commissionId, netCommission: calc.netAmount, projectId: sale.projectId, ownerUid };
    });

    await writeAudit(db, { action: 'sale_completed_and_commission_due', actorUid: uid, actorRole: 'admin', projectId: out.projectId, targetType: 'sale', targetId: saleId, details: out });
    if (out.ownerUid) {
      await emitNotificationSafe(db, {
        recipientUid: out.ownerUid,
        targetRole: 'owner',
        title: 'تم اعتماد صفقة بيع في مشروعك',
        body: `تم إتمام البيع بنجاح وتحديث سجل العمولات في لوحة المشروع (${saleId}).`,
        type: 'rp_sale_completed',
        projectId: out.projectId,
        dedupeKey: `rp_sale_owner_${saleId}_${out.ownerUid}`,
      });
    }
    return out;
  }

  // ONLY Admin records commission collection / settlement / status update
  if (action === 'admin_update_commission') {
    if (!actor.isAdmin) {
      throw new HttpsError('permission-denied', 'تعديل أو تحصيل العمولة محصور بالإدارة الرئيسية فقط');
    }
    const commissionId = String(d.commissionId || '').trim();
    const status = String(d.status || '').trim();
    if (!commissionId || !COMMISSION_STATUSES.includes(status)) {
      throw new HttpsError('invalid-argument', 'بيانات تحديث العمولة غير صالحة');
    }
    const ref = db.collection('rp_commissions').doc(commissionId);
    const snap = await ref.get();
    if (!snap.exists) throw new HttpsError('not-found', 'العمولة غير موجودة');
    await ref.update({
      status,
      receiptNumber: d.receiptNumber ? String(d.receiptNumber).trim() : null,
      updatedByAdminUid: uid,
      updatedAt: FieldValue.serverTimestamp(),
    });
    await writeAudit(db, { action: 'commission_status_updated', actorUid: uid, actorRole: 'admin', projectId: snap.data().projectId, targetType: 'commission', targetId: commissionId, details: { status } });
    return { commissionId, status };
  }

  throw new HttpsError('invalid-argument', 'إجراء البيع أو العمولة غير مدعوم');
}

// 9. Private Documents & Complaints Management
async function rpManageDocumentAndComplaintCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  const d = request.data || {};
  const mode = String(d.mode || '').trim(); // 'submit_doc' | 'review_doc' | 'file_complaint' | 'resolve_complaint'

  if (mode === 'submit_doc') {
    const projectId = String(d.projectId || '').trim();
    const docType = String(d.docType || '').trim();
    const storagePath = String(d.storagePath || '').trim();
    const fileName = String(d.fileName || '').trim();
    if (!projectId || !DOCUMENT_TYPES.includes(docType) || !storagePath || storagePath.startsWith('http')) {
      throw new HttpsError('invalid-argument', 'مسار المستند يجب أن يكون مسار Storage خاص وليس رابطاً عاماً');
    }
    if (detectContactLeakage(fileName, storagePath).blocked) {
      throw new HttpsError('failed-precondition', 'لا يجوز تضمين بيانات تواصل شخصية في اسم أو مسار المستند');
    }
    const pSnap = await db.collection('rp_projects').doc(projectId).get();
    if (!pSnap.exists) throw new HttpsError('not-found', 'المشروع غير موجود');
    if (!actor.isAdmin && !(actor.isManager && actor.assignedProjectIds.includes(projectId))) {
      assertOwnerProjectAccess(actor, projectId, pSnap.data());
    }
    const documentId = db.collection('rp_documents').doc().id;
    await db.collection('rp_documents').doc(documentId).set({
      documentId,
      projectId,
      docType,
      fileName: fileName || null,
      storagePath,
      linkedSaleId: d.linkedSaleId ? String(d.linkedSaleId).trim() : null,
      status: 'pending_review',
      uploadedByUid: uid,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    await emitAdminNotifications(db, {
      title: 'مستند جديد بانتظار المراجعة',
      body: `تم رفع مستند (${docType}) للمشروع وهو بانتظار مراجعة الإدارة.`,
      type: 'rp_document_pending_review',
      projectId,
      requestId: documentId,
      dedupeKey: `rp_doc_sub_admin_${documentId}`,
      excludeUid: uid,
    });
    const pData = pSnap.data() || {};
    if (pData.managerUid && pData.managerUid !== uid) {
      await emitNotificationSafe(db, {
        recipientUid: pData.managerUid,
        targetRole: 'manager',
        title: 'مستند جديد في المشروع المسند إليك',
        body: `تم رفع مستند (${docType}) للمشروع ${pData.name || projectId}.`,
        type: 'rp_document_submitted',
        projectId,
        requestId: documentId,
        dedupeKey: `rp_doc_sub_mgr_${documentId}_${pData.managerUid}`,
      });
    }
    return { documentId, status: 'pending_review' };
  }

  if (mode === 'review_doc') {
    if (!actor.isAdmin) throw new HttpsError('permission-denied', 'اعتماد المستندات محصور بالإدارة');
    const documentId = String(d.documentId || '').trim();
    const status = String(d.status || '').trim();
    const reviewNote = String(d.reviewNote || '').trim();
    if (!documentId || !DOCUMENT_STATUSES.includes(status)) {
      throw new HttpsError('invalid-argument', 'حالة المستند غير صالحة');
    }
    if ((status === 'rejected' || status === 'needs_completion') && !reviewNote) {
      throw new HttpsError('invalid-argument', 'يرجى ذكر سبب الرفض أو الاستكمال المطلوب');
    }
    const docRef = db.collection('rp_documents').doc(documentId);
    const docSnap = await docRef.get();
    if (!docSnap.exists) throw new HttpsError('not-found', 'المستند غير موجود');
    await docRef.update({
      status,
      reviewNote,
      reviewedByAdminUid: uid,
      updatedAt: FieldValue.serverTimestamp(),
    });
    const uploaderUid = docSnap.data().uploadedByUid;
    if (uploaderUid) {
      await emitNotification(db, {
        recipientUid: uploaderUid,
        title: 'تمت مراجعة المستند',
        body: `تم تحديث حالة المستند إلى (${status}) في نظام المشاريع السكنية.`,
        type: 'rp_document_reviewed',
        projectId: docSnap.data().projectId || null,
        dedupeKey: `rp_doc_${documentId}_${status}_${uploaderUid}`,
      });
    }
    return { documentId, status };
  }

  if (mode === 'delete_doc') {
    if (!actor.isAdmin) throw new HttpsError('permission-denied', 'حذف المستندات محصور بالإدارة');
    const documentId = String(d.documentId || '').trim();
    if (!documentId) throw new HttpsError('invalid-argument', 'معرف المستند مطلوب');
    const docRef = db.collection('rp_documents').doc(documentId);
    const docSnap = await docRef.get();
    if (!docSnap.exists) throw new HttpsError('not-found', 'المستند غير موجود');
    const docData = docSnap.data();
    if (docData.linkedSaleId || ['sale_contract', 'mediation_contract'].includes(docData.docType) || docData.status === 'approved') {
      throw new HttpsError('failed-precondition', 'لا يمكن حذف مستند معتمد أو مرتبط بعقد أو معاملة مالية/قانونية');
    }
    await docRef.update({ status: 'expired', archivedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
    return { documentId, status: 'expired' };
  }

  if (mode === 'file_complaint') {
    const projectId = String(d.projectId || '').trim();
    const summary = String(d.summary || '').trim();
    if (!projectId || !summary) throw new HttpsError('invalid-argument', 'تفاصيل الشكوى مطلوبة');
    const complaintId = db.collection('rp_complaints').doc().id;
    await db.collection('rp_complaints').doc(complaintId).set({
      complaintId,
      projectId,
      requestId: d.requestId ? String(d.requestId) : null,
      filedByUid: uid,
      summary,
      status: 'open',
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { complaintId, status: 'open' };
  }

  if (mode === 'resolve_complaint') {
    if (!actor.isAdmin) throw new HttpsError('permission-denied', 'إغلاق النزاعات محصور بالإدارة');
    const complaintId = String(d.complaintId || '').trim();
    const resolution = String(d.resolution || '').trim();
    if (!complaintId || !resolution) throw new HttpsError('invalid-argument', 'قرار الحل مطلوب');
    await db.collection('rp_complaints').doc(complaintId).update({
      status: 'resolved',
      resolution,
      resolvedByAdminUid: uid,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { complaintId, status: 'resolved' };
  }

  throw new HttpsError('invalid-argument', 'العملية غير مدعومة');
}

// 10. Real Role-Scoped KPIs & Reports (Zero fake numbers, strict Owner PII isolation)
async function rpGetDashboardMetricsAndReportsCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);

  let projectsSnap;
  if (actor.isAdmin) {
    projectsSnap = await db.collection('rp_projects').limit(200).get();
  } else if (actor.isManager && actor.assignedProjectIds.length > 0) {
    projectsSnap = await db.collection('rp_projects').where('projectId', 'in', actor.assignedProjectIds.slice(0, 30)).get();
  } else if (actor.isOwner && actor.ownedProjectIds.length > 0) {
    projectsSnap = await db.collection('rp_projects').where('projectId', 'in', actor.ownedProjectIds.slice(0, 30)).get();
  } else {
    throw new HttpsError('permission-denied', 'غير مصرح لك بعرض تقارير المشاريع السكنية');
  }

  const projects = projectsSnap.docs.map((x) => x.data());
  const scopedIds = projects.map((p) => p.projectId);

  const metrics = {
    totalProjects: projects.length,
    publishedProjects: projects.filter((p) => p.status === 'published').length,
    pendingReviewProjects: projects.filter((p) => p.status === 'pending_review').length,
    pausedProjects: projects.filter((p) => p.status === 'paused').length,
    buildings: 0,
    floors: 0,
    units: 0,
    availableUnits: 0,
    reservedUnits: 0,
    soldUnits: 0,
    newRequests: 0,
    reservations: 0,
    sales: 0,
    expectedCommissions: 0,
    dueCommissions: 0,
    collectedCommissions: 0,
    overdueCommissions: 0,
  };

  let buildingsList = [];
  let floorsList = [];
  let unitsList = [];
  let requestsList = [];
  let offersList = [];
  let reservationsList = [];
  let salesList = [];
  let documentsList = [];
  let complaintsList = [];
  let commissionsList = [];
  let appointmentsList = [];
  if (scopedIds.length > 0) {
    const idSlice = scopedIds.slice(0, 30);
    const [bSnap, fSnap, uSnap, rSnap, oSnap, resSnap, sSnap, dSnap, compSnap, cSnap, apptSnap] = await Promise.all([
      db.collection('rp_buildings').where('projectId', 'in', idSlice).limit(500).get(),
      db.collection('rp_floors').where('projectId', 'in', idSlice).limit(500).get(),
      db.collection('rp_units').where('projectId', 'in', idSlice).limit(500).get(),
      db.collection('rp_requests').where('projectId', 'in', idSlice).limit(200).get(),
      db.collection('rp_offers').where('projectId', 'in', idSlice).limit(200).get(),
      db.collection('rp_reservations').where('projectId', 'in', idSlice).limit(200).get(),
      db.collection('rp_sales').where('projectId', 'in', idSlice).limit(200).get(),
      db.collection('rp_documents').where('projectId', 'in', idSlice).limit(200).get(),
      actor.isAdmin || actor.isManager
        ? db.collection('rp_complaints').where('projectId', 'in', idSlice).limit(200).get()
        : Promise.resolve({ docs: [] }),
      actor.isAdmin || actor.isOwner
        ? db.collection('rp_commissions').where('projectId', 'in', idSlice).limit(200).get()
        : Promise.resolve({ docs: [] }),
      db.collection('rp_appointments').where('projectId', 'in', idSlice).limit(200).get(),
    ]);

    metrics.buildings = bSnap.size;
    metrics.floors = fSnap.size;
    metrics.units = uSnap.size;
    for (const d of uSnap.docs) {
      const st = d.data().status;
      if (st === 'available') metrics.availableUnits++;
      if (st === 'reserved' || st === 'temp_reserved' || st === 'pending_reservation_approval') metrics.reservedUnits++;
      if (st === 'sold') metrics.soldUnits++;
    }
    metrics.newRequests = rSnap.docs.filter((d) => d.data().status === 'new').length;
    metrics.reservations = resSnap.size;
    metrics.sales = sSnap.size;
    for (const d of cSnap.docs) {
      const c = d.data();
      const amt = Number(c.netAmount || 0);
      if (c.status === 'expected') metrics.expectedCommissions += amt;
      if (c.status === 'due') metrics.dueCommissions += amt;
      if (c.status === 'collected') metrics.collectedCommissions += amt;
      if (c.status === 'overdue') metrics.overdueCommissions += amt;
    }

    // Strict Owner PII Sanitization!
    buildingsList = bSnap.docs.map((d) => d.data());
    floorsList = fSnap.docs.map((d) => d.data());
    unitsList = uSnap.docs.map((d) => d.data());
    requestsList = rSnap.docs.map((d) => (actor.isAdmin || actor.isManager ? d.data() : sanitizeRequestForOwner(d.data())));
    offersList = oSnap.docs.map((d) => d.data());
    reservationsList = resSnap.docs.map((d) => d.data());
    salesList = sSnap.docs.map((d) => d.data());
    documentsList = dSnap.docs.map((d) => d.data());
    complaintsList = compSnap.docs.map((d) => d.data());
    commissionsList = cSnap.docs.map((d) => d.data());
    appointmentsList = apptSnap.docs.map((d) =>
      actor.isAdmin || actor.isManager ? d.data() : sanitizeAppointmentForOwner(d.data())
    );
  }

  return {
    role: actor.isAdmin ? 'admin' : (actor.isManager ? 'manager' : 'owner'),
    metrics,
    projects,
    buildings: buildingsList,
    floors: floorsList,
    units: unitsList,
    requests: requestsList,
    offers: offersList,
    reservations: reservationsList,
    sales: salesList,
    documents: documentsList,
    complaints: complaintsList,
    commissions: commissionsList,
    appointments: appointmentsList,
  };
}

// 11. G61 Residential Projects Calendar Appointment Engine (100% Free, Zero Deposit, Admin-Confirmed, Atomic Slot Conflict Guard)
function makeSlotLockId(managerUid, dateStr, timeStr) {
  const safeMgr = String(managerUid || 'platform').replace(/[^a-zA-Z0-9_-]/g, '');
  const safeDate = String(dateStr || '').replace(/[^0-9-]/g, '');
  const safeTime = String(timeStr || '').replace(/[^0-9]/g, '');
  return `slot_${safeMgr}_${safeDate}_${safeTime}`;
}

async function rpManageAppointmentCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  const d = request.data || {};
  const action = String(d.action || '').trim();

  // Reject any attempt to pass deposit/payment fields
  if (Number(d.depositAmount || 0) > 0 || Number(d.feeAmount || 0) > 0 || d.paymentRequired === true) {
    throw new HttpsError(
      'failed-precondition',
      'طلب موعد المعاينة في المشاريع السكنية مجاني بالكامل بدون عربون أو رسوم أو دفع مالي'
    );
  }

  // 1) Customer requests an on-site viewing / meeting appointment
  if (action === 'request') {
    const projectId = String(d.projectId || '').trim();
    const unitId = String(d.unitId || '').trim() || null;
    const requestedDate = String(d.requestedDate || '').trim();
    const requestedTime = String(d.requestedTime || '').trim();
    const appointmentType = String(d.appointmentType || 'project_viewing').trim();
    const customerNotes = String(d.customerNotes || '').trim();

    if (!projectId || !isValidAppointmentDate(requestedDate) || !isValidAppointmentTime(requestedTime)) {
      throw new HttpsError('invalid-argument', 'يرجى تحديد المشروع والتاريخ والوقت بصورة صحيحة');
    }
    const requestedAtMs = baghdadDateTimeToUtcMs(requestedDate, requestedTime);
    const serverNowMs = Number.isFinite(Number(opts.nowMs)) ? Number(opts.nowMs) : Date.now();
    if (!Number.isFinite(requestedAtMs) || requestedAtMs <= serverNowMs - 60000) {
      throw new HttpsError('invalid-argument', 'لا يمكن طلب موعد في تاريخ أو وقت سابق؛ يرجى اختيار وقت مستقبلي بتوقيت بغداد');
    }
    if (!APPOINTMENT_TYPES.includes(appointmentType)) {
      throw new HttpsError('invalid-argument', 'نوع اللقاء غير صالح');
    }
    if (detectContactLeakage(customerNotes).blocked) {
      throw new HttpsError('failed-precondition', 'لا يجوز تضمين أرقام تواصل أو روابط خارجية في ملاحظات الموعد');
    }

    const projectSnap = await db.collection('rp_projects').doc(projectId).get();
    if (!projectSnap.exists || projectSnap.data().status !== 'published') {
      throw new HttpsError('failed-precondition', 'المشروع غير متاح لطلب المواعيد حالياً');
    }
    const project = projectSnap.data();

    if (unitId) {
      const unitSnap = await db.collection('rp_units').doc(unitId).get();
      if (!unitSnap.exists || unitSnap.data().projectId !== projectId) {
        throw new HttpsError('not-found', 'الوحدة المحددة غير موجودة في هذا المشروع');
      }
    }

    const idempotencyKey = String(
      d.idempotencyKey || `${uid}_${projectId}_${unitId || 'proj'}_${requestedDate}_${requestedTime}`
    ).trim();
    const appointmentId = `appt_${crypto.createHash('sha256').update(idempotencyKey).digest('hex').slice(0, 20)}`;
    const apptRef = db.collection('rp_appointments').doc(appointmentId);

    const out = await db.runTransaction(async (tx) => {
      const existing = await tx.get(apptRef);
      if (existing.exists) {
        const ex = existing.data();
        return { appointmentId, referenceCode: ex.referenceCode, status: ex.status, idempotent: true };
      }
      const referenceCode = `APT-${Date.now().toString(36).toUpperCase()}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`;
      const customerAlias = `عميل #${referenceCode.slice(-4)}`;
      tx.set(apptRef, {
        appointmentId,
        referenceCode,
        requestId: d.requestId ? String(d.requestId).trim() : null,
        projectId,
        projectName: project.name || '',
        unitId,
        customerUid: uid,
        customerName: actor.name || 'عميل',
        customerAlias,
        managerUid: project.managerUid || null,
        requestedDate,
        requestedTime,
        confirmedDate: null,
        confirmedTime: null,
        alternativeDate: null,
        alternativeTime: null,
        appointmentType,
        status: 'pending_review',
        customerNotes,
        adminNotes: '',
        cancellationReason: null,
        meetingOutcome: null,
        inspectionReport: null,
        isFreeAppointment: true,
        depositAmount: 0,
        paymentRequired: false,
        appointmentAtMs: null,
        reminderStatus: 'not_scheduled',
        reminderRevision: 0,
        reminderSentAt: null,
        reminderId: null,
        reminderAttempts: 0,
        idempotencyKey,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { appointmentId, referenceCode, status: 'pending_review', idempotent: false };
    });

    if (!out.idempotent) {
      await emitAdminNotifications(db, {
        title: 'طلب موعد معاينة جديد',
        body: `وصل طلب موعد جديد (${out.referenceCode}) لمشروع ${project.name} بتاريخ ${requestedDate} الساعة ${requestedTime}.`,
        type: 'rp_appointment_requested',
        projectId,
        requestId: appointmentId,
        dedupeKey: `rp_appt_req_admin_${appointmentId}`,
        excludeUid: uid,
      });
      if (project.managerUid) {
        await emitNotificationSafe(db, {
          recipientUid: project.managerUid,
          targetRole: 'manager',
          title: 'طلب موعد معاينة جديد',
          body: `وصل طلب موعد جديد (${out.referenceCode}) لمشروع ${project.name} بتاريخ ${requestedDate} الساعة ${requestedTime}.`,
          type: 'rp_appointment_requested',
          projectId,
          requestId: appointmentId,
          dedupeKey: `rp_appt_req_${appointmentId}_${project.managerUid}`,
        });
      }
      await emitNotificationSafe(db, {
        recipientUid: uid,
        targetRole: 'customer',
        title: 'تم استلام طلب موعدك',
        body: 'تم إرسال طلب موعدك إلى الإدارة، وسيتم إشعارك بعد مراجعة الموعد وتأكيده.',
        type: 'rp_appointment_received',
        projectId,
        requestId: appointmentId,
        dedupeKey: `rp_appt_rcvd_${appointmentId}_${uid}`,
      });
      await writeAudit(db, {
        action: 'appointment_requested',
        actorUid: uid,
        actorRole: 'customer',
        projectId,
        targetType: 'appointment',
        targetId: appointmentId,
        details: { referenceCode: out.referenceCode, requestedDate, requestedTime, appointmentType, depositAmount: 0 },
      });
    }
    return {
      ...out,
      depositAmount: 0,
      paymentRequired: false,
      message: 'تم إرسال طلب موعدك إلى الإدارة، وسيتم إشعارك بعد مراجعة الموعد وتأكيده.',
    };
  }

  // 2) List appointments (role-scoped, Owner strictly sanitized)
  if (action === 'list') {
    const filterProjectId = d.projectId ? String(d.projectId).trim() : null;
    const filterManagerUid = d.managerUid ? String(d.managerUid).trim() : null;
    const filterStatus = d.status ? String(d.status).trim() : null;

    let snap;
    if (actor.isAdmin) {
      snap = await db.collection('rp_appointments').limit(200).get();
    } else if (actor.isManager && actor.assignedProjectIds.length > 0) {
      snap = await db.collection('rp_appointments').where('projectId', 'in', actor.assignedProjectIds.slice(0, 30)).limit(200).get();
    } else if (actor.isOwner && actor.ownedProjectIds.length > 0) {
      snap = await db.collection('rp_appointments').where('projectId', 'in', actor.ownedProjectIds.slice(0, 30)).limit(200).get();
    } else {
      snap = await db.collection('rp_appointments').where('customerUid', '==', uid).limit(100).get();
    }

    let items = snap.docs.map((x) => x.data());
    if (filterProjectId) items = items.filter((a) => a.projectId === filterProjectId);
    if (filterManagerUid) items = items.filter((a) => a.managerUid === filterManagerUid);
    if (filterStatus) items = items.filter((a) => a.status === filterStatus);

    if (!actor.isAdmin && !actor.isManager && actor.isOwner) {
      items = items.map(sanitizeAppointmentForOwner);
    } else if (!actor.isAdmin && !actor.isManager) {
      // Customer never sees internal adminNotes
      items = items.map((a) => {
        const copy = { ...a };
        delete copy.adminNotes;
        return copy;
      });
    }
    return { appointments: items };
  }

  const appointmentId = String(d.appointmentId || '').trim();
  if (!appointmentId) throw new HttpsError('invalid-argument', 'معرف الموعد مطلوب');
  const apptRef = db.collection('rp_appointments').doc(appointmentId);

  // 3) Admin confirms appointment atomically with manager/time slot conflict lock
  if (action === 'admin_confirm') {
    if (!actor.isAdmin) {
      throw new HttpsError('permission-denied', 'تأكيد الموعد النهائي محصور بالإدارة الرئيسية فقط');
    }
    const confirmedDate = d.confirmedDate ? String(d.confirmedDate).trim() : null;
    const confirmedTime = d.confirmedTime ? String(d.confirmedTime).trim() : null;
    const assignedManagerUid = d.managerUid !== undefined ? (String(d.managerUid || '').trim() || null) : undefined;
    const adminNotes = d.adminNotes !== undefined ? String(d.adminNotes || '').trim() : undefined;

    const out = await db.runTransaction(async (tx) => {
      const snap = await tx.get(apptRef);
      if (!snap.exists) throw new HttpsError('not-found', 'طلب الموعد غير موجود');
      const a = snap.data();
      if (!canAppointmentTransition(a.status, 'confirmed')) {
        throw new HttpsError('failed-precondition', `لا يمكن تأكيد موعد بحالة (${a.status})`);
      }
      const targetDate = confirmedDate || a.requestedDate;
      const targetTime = confirmedTime || a.requestedTime;
      if (!isValidAppointmentDate(targetDate) || !isValidAppointmentTime(targetTime)) {
        throw new HttpsError('invalid-argument', 'تاريخ أو وقت التأكيد غير صالح');
      }
      const targetMgr = assignedManagerUid !== undefined ? assignedManagerUid : (a.managerUid || 'admin_desk');
      const slotId = makeSlotLockId(targetMgr, targetDate, targetTime);
      const slotRef = db.collection('rp_appointment_slots').doc(slotId);
      const slotSnap = await tx.get(slotRef);
      if (slotSnap.exists && slotSnap.data().appointmentId !== appointmentId) {
        throw new HttpsError('failed-precondition', 'يوجد تعارض في جدول المشرف لهذا التاريخ والوقت؛ اختر وقتاً أو مشرفاً آخر');
      }

      const appointmentAtMs = baghdadDateTimeToUtcMs(targetDate, targetTime);
      const nextReminderRevision = Number(a.reminderRevision || 0) + 1;
      tx.set(slotRef, {
        slotId,
        appointmentId,
        projectId: a.projectId,
        managerUid: targetMgr,
        date: targetDate,
        time: targetTime,
        lockedAt: FieldValue.serverTimestamp(),
      });
      tx.update(apptRef, {
        status: 'confirmed',
        confirmedDate: targetDate,
        confirmedTime: targetTime,
        appointmentAtMs,
        reminderStatus: 'pending',
        reminderRevision: nextReminderRevision,
        reminderSentAt: null,
        reminderId: null,
        reminderClaimedAtMs: null,
        reminderAttempts: 0,
        managerUid: targetMgr === 'admin_desk' ? null : targetMgr,
        slotLockId: slotId,
        ...(adminNotes !== undefined ? { adminNotes } : {}),
        confirmedByAdminUid: uid,
        confirmedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return {
        appointmentId,
        status: 'confirmed',
        confirmedDate: targetDate,
        confirmedTime: targetTime,
        managerUid: targetMgr === 'admin_desk' ? null : targetMgr,
        customerUid: a.customerUid,
        projectId: a.projectId,
        referenceCode: a.referenceCode,
      };
    });

    await emitNotificationSafe(db, {
      recipientUid: out.customerUid,
      title: 'تم تأكيد موعد المعاينة',
      body: `تم تأكيد موعدك (${out.referenceCode}) بتاريخ ${out.confirmedDate} الساعة ${out.confirmedTime} عبر منصة عقارات الأنبار.`,
      type: 'rp_appointment_confirmed',
      projectId: out.projectId,
      requestId: appointmentId,
      dedupeKey: `rp_appt_conf_${appointmentId}_${out.confirmedDate}_${out.confirmedTime}_${out.customerUid}`,
    });
    if (out.managerUid) {
      await emitNotificationSafe(db, {
        recipientUid: out.managerUid,
        title: 'تم إسناد موعد معاينة مؤكد',
        body: `لديك موعد مؤكد (${out.referenceCode}) بتاريخ ${out.confirmedDate} الساعة ${out.confirmedTime}.`,
        type: 'rp_appointment_assigned',
        projectId: out.projectId,
        requestId: appointmentId,
        dedupeKey: `rp_appt_mgr_${appointmentId}_${out.managerUid}`,
      });
    }
    await writeAudit(db, {
      action: 'appointment_confirmed',
      actorUid: uid,
      actorRole: 'admin',
      projectId: out.projectId,
      targetType: 'appointment',
      targetId: appointmentId,
      details: { confirmedDate: out.confirmedDate, confirmedTime: out.confirmedTime, managerUid: out.managerUid },
    });
    return out;
  }

  // 4) Admin proposes alternative date & time
  if (action === 'admin_propose_alternative') {
    if (!actor.isAdmin) {
      throw new HttpsError('permission-denied', 'اقتراح موعد بديل محصور بالإدارة الرئيسية');
    }
    const alternativeDate = String(d.alternativeDate || '').trim();
    const alternativeTime = String(d.alternativeTime || '').trim();
    if (!isValidAppointmentDate(alternativeDate) || !isValidAppointmentTime(alternativeTime)) {
      throw new HttpsError('invalid-argument', 'التاريخ أو الوقت البديل غير صالح');
    }
    const snap = await apptRef.get();
    if (!snap.exists) throw new HttpsError('not-found', 'طلب الموعد غير موجود');
    const a = snap.data();
    if (!canAppointmentTransition(a.status, 'customer_confirmation_pending')) {
      throw new HttpsError('failed-precondition', 'لا يمكن اقتراح موعد بديل لهذه الحالة');
    }
    await apptRef.update({
      status: 'customer_confirmation_pending',
      alternativeDate,
      alternativeTime,
      ...(d.managerUid !== undefined ? { managerUid: String(d.managerUid || '').trim() || null } : {}),
      ...(d.adminNotes !== undefined ? { adminNotes: String(d.adminNotes || '').trim() } : {}),
      updatedAt: FieldValue.serverTimestamp(),
    });
    await emitNotification(db, {
      recipientUid: a.customerUid,
      title: 'تم اقتراح موعد بديل للمعاينة',
      body: `اقترحت الإدارة موعداً بديلاً للطلب ${a.referenceCode} بتاريخ ${alternativeDate} الساعة ${alternativeTime}. يرجى تأكيد الموافقة.`,
      type: 'rp_appointment_alternative',
      projectId: a.projectId,
      requestId: appointmentId,
      dedupeKey: `rp_appt_alt_${appointmentId}_${alternativeDate}_${alternativeTime}_${a.customerUid}`,
    });
    await writeAudit(db, {
      action: 'appointment_alternative_proposed',
      actorUid: uid,
      actorRole: 'admin',
      projectId: a.projectId,
      targetType: 'appointment',
      targetId: appointmentId,
      details: { alternativeDate, alternativeTime },
    });
    return { appointmentId, status: 'customer_confirmation_pending', alternativeDate, alternativeTime };
  }

  // 5) Customer accepts admin's proposed alternative date/time (atomic slot lock)
  if (action === 'customer_accept_alternative') {
    const out = await db.runTransaction(async (tx) => {
      const snap = await tx.get(apptRef);
      if (!snap.exists) throw new HttpsError('not-found', 'الموعد غير موجود');
      const a = snap.data();
      if (a.customerUid !== uid && !actor.isAdmin) {
        throw new HttpsError('permission-denied', 'غير مصرح لك بقبول هذا الموعد البديل');
      }
      if (a.status !== 'customer_confirmation_pending' || !a.alternativeDate || !a.alternativeTime) {
        throw new HttpsError('failed-precondition', 'لا يوجد موعد بديل بانتظار موافقتك');
      }
      const targetMgr = a.managerUid || 'admin_desk';
      const slotId = makeSlotLockId(targetMgr, a.alternativeDate, a.alternativeTime);
      const slotRef = db.collection('rp_appointment_slots').doc(slotId);
      const slotSnap = await tx.get(slotRef);
      if (slotSnap.exists && slotSnap.data().appointmentId !== appointmentId) {
        throw new HttpsError('failed-precondition', 'الوقت البديل لم يعد متاحاً؛ يرجى طلب وقت آخر');
      }
      const appointmentAtMs = baghdadDateTimeToUtcMs(a.alternativeDate, a.alternativeTime);
      const nextReminderRevision = Number(a.reminderRevision || 0) + 1;
      tx.set(slotRef, {
        slotId,
        appointmentId,
        projectId: a.projectId,
        managerUid: targetMgr,
        date: a.alternativeDate,
        time: a.alternativeTime,
        lockedAt: FieldValue.serverTimestamp(),
      });
      tx.update(apptRef, {
        status: 'rescheduled',
        confirmedDate: a.alternativeDate,
        confirmedTime: a.alternativeTime,
        appointmentAtMs,
        reminderStatus: 'pending',
        reminderRevision: nextReminderRevision,
        reminderSentAt: null,
        reminderId: null,
        reminderClaimedAtMs: null,
        reminderAttempts: 0,
        slotLockId: slotId,
        confirmedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return {
        appointmentId,
        status: 'rescheduled',
        confirmedDate: a.alternativeDate,
        confirmedTime: a.alternativeTime,
        managerUid: a.managerUid,
        projectId: a.projectId,
        referenceCode: a.referenceCode,
      };
    });
    if (out.managerUid) {
      await emitNotification(db, {
        recipientUid: out.managerUid,
        title: 'وافق العميل على الموعد البديل',
        body: `تم اعتماد الموعد البديل (${out.referenceCode}) بتاريخ ${out.confirmedDate} الساعة ${out.confirmedTime}.`,
        type: 'rp_appointment_rescheduled',
        projectId: out.projectId,
        requestId: appointmentId,
        dedupeKey: `rp_appt_acc_${appointmentId}_${out.confirmedDate}_${out.confirmedTime}_${out.managerUid}`,
      });
    }
    await writeAudit(db, {
      action: 'appointment_alternative_accepted',
      actorUid: uid,
      actorRole: actor.isAdmin ? 'admin' : 'customer',
      projectId: out.projectId,
      targetType: 'appointment',
      targetId: appointmentId,
      details: { confirmedDate: out.confirmedDate, confirmedTime: out.confirmedTime },
    });
    return out;
  }

  // 5b) Customer rejects proposed alternative (leaves ZERO slot lock, returns to pending_review)
  if (action === 'customer_reject_alternative') {
    const reason = String(d.reason || '').trim();
    const out = await db.runTransaction(async (tx) => {
      const snap = await tx.get(apptRef);
      if (!snap.exists) throw new HttpsError('not-found', 'الموعد غير موجود');
      const a = snap.data();
      if (a.customerUid !== uid && !actor.isAdmin) {
        throw new HttpsError('permission-denied', 'غير مصرح لك برفض هذا الموعد البديل');
      }
      if (a.status !== 'customer_confirmation_pending') {
        throw new HttpsError('failed-precondition', 'لا يوجد موعد بديل معلق حالياً');
      }
      if (a.slotLockId) {
        tx.delete(db.collection('rp_appointment_slots').doc(a.slotLockId));
      }
      tx.update(apptRef, {
        status: 'pending_review',
        alternativeDate: null,
        alternativeTime: null,
        slotLockId: null,
        reminderStatus: 'not_scheduled',
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { appointmentId, status: 'pending_review', managerUid: a.managerUid, projectId: a.projectId, referenceCode: a.referenceCode };
    });
    if (out.managerUid) {
      await emitNotification(db, {
        recipientUid: out.managerUid,
        title: 'لم يناسب العميل الموعد البديل',
        body: `طلب العميل إعادة تنسيق الموعد (${out.referenceCode}) لعدم ملاءمة الوقت البديل.`,
        type: 'rp_appointment_alternative_rejected',
        projectId: out.projectId,
        requestId: appointmentId,
        dedupeKey: `rp_appt_alt_rej_${appointmentId}_${Date.now()}_${out.managerUid}`,
      });
    }
    await writeAudit(db, {
      action: 'appointment_alternative_rejected',
      actorUid: uid,
      actorRole: actor.isAdmin ? 'admin' : 'customer',
      projectId: out.projectId,
      targetType: 'appointment',
      targetId: appointmentId,
      details: { reason: reason || null },
    });
    return { appointmentId, status: 'pending_review' };
  }

  // 6) Admin reschedules confirmed/rescheduled appointment atomically
  if (action === 'admin_reschedule') {
    if (!actor.isAdmin) {
      throw new HttpsError('permission-denied', 'إعادة جدولة الموعد محصورة بالإدارة الرئيسية');
    }
    const newDate = String(d.confirmedDate || d.newDate || '').trim();
    const newTime = String(d.confirmedTime || d.newTime || '').trim();
    if (!isValidAppointmentDate(newDate) || !isValidAppointmentTime(newTime)) {
      throw new HttpsError('invalid-argument', 'تاريخ أو وقت إعادة الجدولة غير صالح');
    }
    const out = await db.runTransaction(async (tx) => {
      const snap = await tx.get(apptRef);
      if (!snap.exists) throw new HttpsError('not-found', 'الموعد غير موجود');
      const a = snap.data();
      if (!canAppointmentTransition(a.status, 'rescheduled')) {
        throw new HttpsError('failed-precondition', 'لا يمكن إعادة جدولة موعد بهذه الحالة');
      }
      const targetMgr = d.managerUid !== undefined ? (String(d.managerUid || '').trim() || 'admin_desk') : (a.managerUid || 'admin_desk');
      const newSlotId = makeSlotLockId(targetMgr, newDate, newTime);
      const newSlotRef = db.collection('rp_appointment_slots').doc(newSlotId);
      const newSlotSnap = await tx.get(newSlotRef);
      if (newSlotSnap.exists && newSlotSnap.data().appointmentId !== appointmentId) {
        throw new HttpsError('failed-precondition', 'يوجد تعارض في جدول المشرف في الوقت الجديد');
      }
      if (a.slotLockId && a.slotLockId !== newSlotId) {
        tx.delete(db.collection('rp_appointment_slots').doc(a.slotLockId));
      }
      const appointmentAtMs = baghdadDateTimeToUtcMs(newDate, newTime);
      const nextReminderRevision = Number(a.reminderRevision || 0) + 1;
      tx.set(newSlotRef, {
        slotId: newSlotId,
        appointmentId,
        projectId: a.projectId,
        managerUid: targetMgr,
        date: newDate,
        time: newTime,
        lockedAt: FieldValue.serverTimestamp(),
      });
      tx.update(apptRef, {
        status: 'rescheduled',
        confirmedDate: newDate,
        confirmedTime: newTime,
        appointmentAtMs,
        reminderStatus: 'pending',
        reminderRevision: nextReminderRevision,
        reminderSentAt: null,
        reminderId: null,
        reminderClaimedAtMs: null,
        reminderAttempts: 0,
        managerUid: targetMgr === 'admin_desk' ? null : targetMgr,
        slotLockId: newSlotId,
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { appointmentId, status: 'rescheduled', confirmedDate: newDate, confirmedTime: newTime, customerUid: a.customerUid, projectId: a.projectId, referenceCode: a.referenceCode };
    });
    await emitNotification(db, {
      recipientUid: out.customerUid,
      title: 'تمت إعادة جدولة موعد المعاينة',
      body: `تم تحديث موعدك (${out.referenceCode}) إلى ${out.confirmedDate} الساعة ${out.confirmedTime}.`,
      type: 'rp_appointment_rescheduled',
      projectId: out.projectId,
      requestId: appointmentId,
      dedupeKey: `rp_appt_resch_${appointmentId}_${out.confirmedDate}_${out.confirmedTime}_${out.customerUid}`,
    });
    await writeAudit(db, { action: 'appointment_rescheduled', actorUid: uid, actorRole: 'admin', projectId: out.projectId, targetType: 'appointment', targetId: appointmentId });
    return out;
  }

  // 7) Admin rejects appointment request (reason required)
  if (action === 'admin_reject') {
    if (!actor.isAdmin) throw new HttpsError('permission-denied', 'رفض طلبات المواعيد محصور بالإدارة');
    const reason = String(d.reason || '').trim();
    if (!reason) throw new HttpsError('invalid-argument', 'سبب الرفض مطلوب');
    const snap = await apptRef.get();
    if (!snap.exists) throw new HttpsError('not-found', 'الموعد غير موجود');
    const a = snap.data();
    if (!canAppointmentTransition(a.status, 'rejected')) {
      throw new HttpsError('failed-precondition', 'لا يمكن رفض موعد بهذه الحالة');
    }
    await apptRef.update({
      status: 'rejected',
      cancellationReason: reason,
      reminderStatus: 'cancelled',
      updatedAt: FieldValue.serverTimestamp(),
    });
    await emitNotification(db, {
      recipientUid: a.customerUid,
      title: 'تعذر اعتماد طلب الموعد',
      body: `تم رفض طلب الموعد (${a.referenceCode}): ${reason}`,
      type: 'rp_appointment_rejected',
      projectId: a.projectId,
      requestId: appointmentId,
      dedupeKey: `rp_appt_rej_${appointmentId}_${a.customerUid}`,
    });
    await writeAudit(db, { action: 'appointment_rejected', actorUid: uid, actorRole: 'admin', projectId: a.projectId, targetType: 'appointment', targetId: appointmentId, details: { reason } });
    return { appointmentId, status: 'rejected' };
  }

  // 8) Cancel appointment (Customer for own OR Admin with reason) — releases slot lock atomically
  if (action === 'cancel') {
    const reason = String(d.reason || '').trim();
    const out = await db.runTransaction(async (tx) => {
      const snap = await tx.get(apptRef);
      if (!snap.exists) throw new HttpsError('not-found', 'الموعد غير موجود');
      const a = snap.data();
      const isCust = a.customerUid === uid;
      if (!actor.isAdmin && !isCust) {
        throw new HttpsError('permission-denied', 'غير مصرح لك بإلغاء هذا الموعد');
      }
      const nextStatus = actor.isAdmin && !isCust ? 'cancelled_by_admin' : 'cancelled_by_customer';
      if (nextStatus === 'cancelled_by_admin' && !reason) {
        throw new HttpsError('invalid-argument', 'سبب إلغاء الموعد مطلوب');
      }
      if (!canAppointmentTransition(a.status, nextStatus)) {
        throw new HttpsError('failed-precondition', 'لا يمكن إلغاء موعد مغلق بالفعل');
      }
      if (a.slotLockId) {
        tx.delete(db.collection('rp_appointment_slots').doc(a.slotLockId));
      }
      tx.update(apptRef, {
        status: nextStatus,
        cancellationReason: reason || 'إلغاء من العميل',
        slotLockId: null,
        reminderStatus: 'cancelled',
        cancelledAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { appointmentId, status: nextStatus, customerUid: a.customerUid, managerUid: a.managerUid, projectId: a.projectId, referenceCode: a.referenceCode };
    });
    const notifyTarget = out.status === 'cancelled_by_admin' ? out.customerUid : out.managerUid;
    if (notifyTarget) {
      await emitNotification(db, {
        recipientUid: notifyTarget,
        title: 'تم إلغاء موعد المعاينة',
        body: `تم إلغاء الموعد (${out.referenceCode}) في نظام المشاريع السكنية.`,
        type: 'rp_appointment_cancelled',
        projectId: out.projectId,
        requestId: appointmentId,
        dedupeKey: `rp_appt_cancel_${appointmentId}_${out.status}_${notifyTarget}`,
      });
    }
    await writeAudit(db, { action: 'appointment_cancelled', actorUid: uid, actorRole: actor.isAdmin ? 'admin' : 'customer', projectId: out.projectId, targetType: 'appointment', targetId: appointmentId });
    return { appointmentId, status: out.status };
  }

  // 9) Complete meeting / mark no_show (Admin or assigned Manager)
  if (action === 'complete' || action === 'no_show') {
    const snap = await apptRef.get();
    if (!snap.exists) throw new HttpsError('not-found', 'الموعد غير موجود');
    const a = snap.data();
    assertManagerProjectAccess(actor, a.projectId);
    const nextStatus = action === 'no_show' ? 'no_show' : 'completed';
    if (!canAppointmentTransition(a.status, nextStatus)) {
      throw new HttpsError('failed-precondition', 'لا يمكن إغلاق موعد غير مؤكد');
    }
    const meetingOutcome = String(d.meetingOutcome || '').trim();
    const inspectionReport = String(d.inspectionReport || '').trim();
    await apptRef.update({
      status: nextStatus,
      meetingOutcome,
      inspectionReport,
      reminderStatus: 'cancelled',
      ...(d.adminNotes !== undefined ? { adminNotes: String(d.adminNotes || '').trim() } : {}),
      completedByUid: uid,
      completedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    if (nextStatus === 'completed') {
      await emitNotification(db, {
        recipientUid: a.customerUid,
        title: 'تم تسجيل اكتمال لقاء المعاينة',
        body: `شكراً لحضورك موعد المعاينة (${a.referenceCode}) عبر عقارات الأنبار.`,
        type: 'rp_appointment_completed',
        projectId: a.projectId,
        requestId: appointmentId,
        dedupeKey: `rp_appt_done_${appointmentId}_${a.customerUid}`,
      });
    }
    await writeAudit(db, { action: `appointment_${nextStatus}`, actorUid: uid, actorRole: actor.isAdmin ? 'admin' : 'manager', projectId: a.projectId, targetType: 'appointment', targetId: appointmentId });
    return { appointmentId, status: nextStatus };
  }

  throw new HttpsError('invalid-argument', 'إجراء الموعد غير مدعوم');
}

exports.rpSaveProject = onCall((req) => rpSaveProjectCore(req));
exports.rpAssignProjectRole = onCall((req) => rpAssignProjectRoleCore(req));
exports.rpSaveStructure = onCall((req) => rpSaveStructureCore(req));
exports.rpSubmitMediationRequest = onCall((req) => rpSubmitMediationRequestCore(req));
exports.rpSendMediationMessage = onCall((req) => rpSendMediationMessageCore(req));
exports.rpManageOffer = onCall((req) => rpManageOfferCore(req));
exports.rpManageReservation = onCall((req) => rpManageReservationCore(req));
exports.rpManageSaleAndCommission = onCall((req) => rpManageSaleAndCommissionCore(req));
exports.rpManageDocumentAndComplaint = onCall((req) => rpManageDocumentAndComplaintCore(req));
exports.rpGetDashboardMetricsAndReports = onCall((req) => rpGetDashboardMetricsAndReportsCore(req));
exports.rpManageAppointment = onCall((req) => rpManageAppointmentCore(req));

// 13. G121 Residential Banners Management (Admin-only write; links strictly to published projects)
async function rpManageBannerCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  if (!actor.isAdmin) {
    throw new HttpsError('permission-denied', 'إدارة بنرات المشاريع محصورة بالإدارة الرئيسية');
  }
  const d = request.data || {};
  const action = String(d.action || 'save').trim();

  if (action === 'delete') {
    const bannerId = String(d.bannerId || '').trim();
    if (!bannerId) throw new HttpsError('invalid-argument', 'معرف البنر مطلوب');
    await db.collection('rp_banners').doc(bannerId).delete();
    await writeAudit(db, { action: 'rp_banner_deleted', actorUid: uid, actorRole: 'admin', targetType: 'banner', targetId: bannerId });
    return { bannerId, deleted: true };
  }

  if (action === 'reorder') {
    const items = Array.isArray(d.items) ? d.items : [];
    const batch = db.batch();
    for (const item of items) {
      const bId = String(item && item.bannerId ? item.bannerId : '').trim();
      if (!bId) continue;
      batch.set(db.collection('rp_banners').doc(bId), {
        order: Number(item.order || 0),
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }
    await batch.commit();
    return { reordered: items.length };
  }

  const projectId = String(d.projectId || '').trim();
  const title = String(d.title || '').trim();
  const imageUrl = String(d.imageUrl || '').trim();
  if (!projectId || !title) {
    throw new HttpsError('invalid-argument', 'المجمع المرتبط وعنوان البنر مطلوبان');
  }
  const projSnap = await db.collection('rp_projects').doc(projectId).get();
  if (!projSnap.exists) {
    throw new HttpsError('not-found', 'المجمع المرتبط غير موجود');
  }
  const proj = projSnap.data() || {};
  const isActive = d.isActive !== false;
  if (isActive && (proj.status !== 'published' || proj.isVisible !== true)) {
    throw new HttpsError('failed-precondition', 'لا يمكن تفعيل بنر لمجمع غير منشور');
  }

  const bannerId = String(d.bannerId || '').trim() || db.collection('rp_banners').doc().id;
  const payload = {
    bannerId,
    projectId,
    title,
    subtitle: String(d.subtitle || '').trim(),
    ctaText: String(d.ctaText || 'عرض المشروع').trim(),
    imageUrl: imageUrl || String(proj.coverImageUrl || '').trim(),
    isActive,
    order: Number(d.order || 0),
    startDateMs: d.startDateMs !== undefined && d.startDateMs !== null ? Number(d.startDateMs) : null,
    endDateMs: d.endDateMs !== undefined && d.endDateMs !== null ? Number(d.endDateMs) : null,
    updatedAt: FieldValue.serverTimestamp(),
    updatedBy: uid,
  };
  await db.collection('rp_banners').doc(bannerId).set(payload, { merge: true });
  await writeAudit(db, { action: 'rp_banner_saved', actorUid: uid, actorRole: 'admin', projectId, targetType: 'banner', targetId: bannerId });
  return { bannerId, projectId, isActive };
}

// 14. G121 Official Sales Center Settings (Platform Mediation Channel ONLY — never exposes Owner PII)
async function rpSaveSalesCenterSettingsCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  if (!actor.isAdmin) {
    throw new HttpsError('permission-denied', 'إعدادات مركز المبيعات محصورة بالإدارة الرئيسية');
  }
  const d = request.data || {};
  const projectId = String(d.projectId || '').trim() || null;
  const docId = projectId ? `sales_center_${projectId}` : 'sales_center';
  const centerName = String(d.centerName || 'مركز مبيعات عقارات الأنبار').trim();
  const payload = {
    docId,
    projectId,
    centerName,
    officialPhone: String(d.officialPhone || '').trim(),
    officialWhatsapp: String(d.officialWhatsapp || '').trim(),
    workingHours: String(d.workingHours || '').trim(),
    shortDescription: String(d.shortDescription || '').trim(),
    contactMessage: String(d.contactMessage || '').trim(),
    isEnabled: d.isEnabled !== false,
    channelOrder: Array.isArray(d.channelOrder) && d.channelOrder.length > 0
      ? d.channelOrder.map(String)
      : ['appointment', 'mediation', 'phone', 'whatsapp'],
    updatedAt: FieldValue.serverTimestamp(),
    updatedBy: uid,
  };
  await db.collection('rp_settings').doc(docId).set(payload, { merge: true });
  await writeAudit(db, { action: 'rp_sales_center_saved', actorUid: uid, actorRole: 'admin', projectId, targetType: 'settings', targetId: docId });
  return { docId, projectId, isEnabled: payload.isEnabled };
}

exports.rpManageBanner = onCall((req) => rpManageBannerCore(req));
exports.rpSaveSalesCenterSettings = onCall((req) => rpSaveSalesCenterSettingsCore(req));

// 12. G62/G63 Scheduled Appointment Reminders (Asia/Baghdad, Cursor-Paginated Batches, Atomic Claim, Per-Recipient Delivery Tracking, Retry-Safe, PII-Free)
const STALE_CLAIM_MS = 5 * 60 * 1000;

async function rpSendAppointmentRemindersCore(opts = {}) {
  const db = getDb(opts);
  const nowMs = Number.isFinite(Number(opts.nowMs)) ? Number(opts.nowMs) : Date.now();
  const batchSize = Math.max(1, Math.min(200, Number(opts.batchSize || 100)));
  const maxBatches = Math.max(1, Math.min(50, Number(opts.maxBatches || 20)));
  const maxRuntimeMs = Math.max(5000, Number(opts.maxRuntimeMs || 45000));
  const concurrency = Math.max(1, Math.min(20, Number(opts.concurrency || 10)));
  const startedAtMs = Date.now();

  const notifyFn = typeof opts.emitNotificationOverride === 'function'
    ? opts.emitNotificationOverride
    : (payload) => emitNotification(db, payload);

  // Configurable reminder lead time from settings/rp_appointments_config (default 120 minutes)
  let leadMinutes = 120;
  try {
    const cfgSnap = await db.collection('settings').doc('rp_appointments_config').get();
    if (cfgSnap.exists && Number.isFinite(Number(cfgSnap.data().reminderLeadMinutes))) {
      leadMinutes = Math.max(15, Math.min(1440, Number(cfgSnap.data().reminderLeadMinutes)));
    }
  } catch (_) {
    // Fallback safely to 120 minutes if config doc unavailable
  }

  const summary = { checked: 0, batches: 0, claimed: 0, sent: 0, skipped: 0, failed: 0, leadMinutes };
  let lastDocId = null;

  async function processSingleDoc(docSnap) {
    try {
      const appt = docSnap.data() || {};
      const appointmentId = docSnap.id;

    const isStaleClaim =
      appt.reminderStatus === 'claimed' &&
      Number.isFinite(Number(appt.reminderClaimedAtMs)) &&
      nowMs - Number(appt.reminderClaimedAtMs) >= STALE_CLAIM_MS;

    const candidateForCheck = isStaleClaim ? { ...appt, reminderStatus: 'failed_retryable' } : appt;
    if (!isAppointmentReminderDue(candidateForCheck, nowMs, leadMinutes)) {
      summary.skipped++;
      return;
    }

    const claimToken = crypto.randomBytes(8).toString('hex');
    const apptRef = db.collection('rp_appointments').doc(appointmentId);

    // Atomic transaction claim: guarantees concurrent runs NEVER double-claim
    const claimed = await db.runTransaction(async (tx) => {
      const freshSnap = await tx.get(apptRef);
      if (!freshSnap.exists) return null;
      const fresh = freshSnap.data() || {};
      if (!['confirmed', 'rescheduled'].includes(fresh.status)) return null;
      const freshStale =
        fresh.reminderStatus === 'claimed' &&
        Number.isFinite(Number(fresh.reminderClaimedAtMs)) &&
        nowMs - Number(fresh.reminderClaimedAtMs) >= STALE_CLAIM_MS;
      if (!['pending', 'failed_retryable'].includes(fresh.reminderStatus) && !freshStale) {
        return null;
      }
      if (Number(fresh.reminderAttempts || 0) >= 3) return null;
      const checkObj = freshStale ? { ...fresh, reminderStatus: 'failed_retryable' } : fresh;
      if (!isAppointmentReminderDue(checkObj, nowMs, leadMinutes)) return null;

      const rev = Number(fresh.reminderRevision || 1);
      const sameRev = Number(fresh.reminderDeliveryRevision || 0) === rev;
      tx.update(apptRef, {
        reminderStatus: 'claimed',
        reminderClaimedAtMs: nowMs,
        reminderClaimToken: claimToken,
        reminderDeliveryRevision: rev,
        reminderCustomerSent: sameRev ? fresh.reminderCustomerSent === true : false,
        reminderManagerSent: sameRev ? fresh.reminderManagerSent === true : false,
        updatedAt: FieldValue.serverTimestamp(),
      });
      return {
        appointmentId,
        referenceCode: fresh.referenceCode || appointmentId,
        projectId: fresh.projectId || null,
        projectName: fresh.projectName || 'المشروع السكني',
        customerUid: fresh.customerUid || null,
        managerUid: fresh.managerUid || null,
        confirmedDate: fresh.confirmedDate || '',
        confirmedTime: fresh.confirmedTime || '',
        reminderRevision: rev,
        reminderAttempts: Number(fresh.reminderAttempts || 0),
        customerAlreadySent: sameRev && fresh.reminderCustomerSent === true,
        managerAlreadySent: sameRev && fresh.reminderManagerSent === true,
      };
    });

    if (!claimed) {
      summary.skipped++;
      return;
    }
    summary.claimed++;

    const reminderId = `rp_appt_rem_${appointmentId}_rev${claimed.reminderRevision}`;
    let customerSent = claimed.customerAlreadySent || !claimed.customerUid;
    let managerSent = claimed.managerAlreadySent || !claimed.managerUid;
    let lastErrCode = null;

    if (!customerSent && claimed.customerUid) {
      try {
        await notifyFn({
          recipientUid: claimed.customerUid,
          title: 'تذكير بموعد المعاينة القادم',
          body: `تذكير بموعدك المؤكد (${claimed.referenceCode}) في ${claimed.projectName} بتاريخ ${claimed.confirmedDate} الساعة ${claimed.confirmedTime} (توقيت بغداد).`,
          type: 'rp_appointment_reminder',
          projectId: claimed.projectId,
          requestId: appointmentId,
          dedupeKey: `${reminderId}_cust_${claimed.customerUid}`,
        });
        customerSent = true;
      } catch (err) {
        lastErrCode = String(err && err.code ? err.code : 'customer_notify_failed').slice(0, 64);
      }
    }

    if (!managerSent && claimed.managerUid) {
      try {
        await notifyFn({
          recipientUid: claimed.managerUid,
          title: 'تذكير بموعد معاينة مسند إليك',
          body: `لديك موعد معاينة قادم (${claimed.referenceCode}) بتاريخ ${claimed.confirmedDate} الساعة ${claimed.confirmedTime} (توقيت بغداد).`,
          type: 'rp_appointment_reminder_manager',
          projectId: claimed.projectId,
          requestId: appointmentId,
          dedupeKey: `${reminderId}_mgr_${claimed.managerUid}`,
        });
        managerSent = true;
      } catch (err) {
        lastErrCode = String(err && err.code ? err.code : 'manager_notify_failed').slice(0, 64);
      }
    }

    const allDelivered = customerSent && managerSent;
    if (allDelivered) {
      await db.runTransaction(async (tx) => {
        const s = await tx.get(apptRef);
        if (!s.exists) return;
        const cur = s.data() || {};
        if (cur.reminderClaimToken !== claimToken || Number(cur.reminderRevision || 0) !== claimed.reminderRevision) {
          return;
        }
        tx.update(apptRef, {
          reminderStatus: 'sent',
          reminderSentAt: FieldValue.serverTimestamp(),
          reminderId,
          reminderCustomerSent: true,
          reminderManagerSent: true,
          reminderAttempts: claimed.reminderAttempts + 1,
          updatedAt: FieldValue.serverTimestamp(),
        });
      });
      await writeAudit(db, {
        action: 'appointment_reminder_sent',
        actorUid: 'system_scheduler',
        actorRole: 'system',
        projectId: claimed.projectId,
        targetType: 'appointment',
        targetId: appointmentId,
        details: { reminderId, revision: claimed.reminderRevision },
      });
      summary.sent++;
    } else {
      const nextAttempts = claimed.reminderAttempts + 1;
      await apptRef.update({
        reminderStatus: nextAttempts >= 3 ? 'failed_permanent' : 'failed_retryable',
        reminderCustomerSent: customerSent,
        reminderManagerSent: managerSent,
        reminderAttempts: nextAttempts,
        reminderLastErrorCode: lastErrCode || 'notify_failed',
        updatedAt: FieldValue.serverTimestamp(),
      }).catch(() => {});
      summary.failed++;
    }
    } catch (unexpectedErr) {
      // Isolate per-worker unexpected exception so sibling workers in Promise.all never abort
      summary.failed++;
      const apptId = docSnap && docSnap.id ? docSnap.id : null;
      if (apptId) {
        await db.collection('rp_appointments').doc(apptId).update({
          reminderStatus: 'failed_retryable',
          reminderLastErrorCode: String(unexpectedErr && unexpectedErr.code ? unexpectedErr.code : 'worker_exception').slice(0, 64),
          updatedAt: FieldValue.serverTimestamp(),
        }).catch(() => {});
      }
    }
  }

  // Cursor-paginated batches ordered by immutable documentId() with bounded parallel workers
  for (let b = 0; b < maxBatches; b++) {
    if (Date.now() - startedAtMs >= maxRuntimeMs) break;

    let q = db
      .collection('rp_appointments')
      .where('reminderStatus', 'in', ['pending', 'failed_retryable', 'claimed'])
      .orderBy(FieldPath.documentId())
      .limit(batchSize);
    if (lastDocId) {
      q = q.startAfter(lastDocId);
    }
    const snap = await q.get();
    if (snap.empty) break;

    summary.batches++;
    summary.checked += snap.size;
    lastDocId = snap.docs[snap.docs.length - 1].id;

    for (let i = 0; i < snap.docs.length; i += concurrency) {
      if (Date.now() - startedAtMs >= maxRuntimeMs) break;
      const chunk = snap.docs.slice(i, i + concurrency);
      await Promise.all(chunk.map(processSingleDoc));
    }

    if (snap.size < batchSize) break;
  }

  return summary;
}

// 15. G148 Residential Complex Verification System (Independent of Office Verification)
const VERIFICATION_STATUSES = [
  'not_submitted',
  'draft',
  'under_review',
  'needs_documents',
  'verified',
  'rejected',
  'suspended',
  'expired',
];

const VERIFICATION_DOC_TYPES = [
  'owner_identity',
  'company_registration',
  'land_deed',
  'investment_license',
  'building_permit',
  'approved_master_plan',
  'official_authorization',
  'completion_certificate',
  'additional_document',
];

async function rpManageVerificationCore(request, opts = {}) {
  const db = getDb(opts);
  const uid = requireAuth(request);
  const actor = await getActorContext(db, uid);
  const d = request.data || {};
  const action = String(d.action || '').trim();
  const projectId = String(d.projectId || '').trim();

  if (action === 'list') {
    if (!actor.isAdmin) {
      throw new HttpsError('permission-denied', 'عرض جميع طلبات التوثيق محصور بالإدارة الرئيسية');
    }
    const snap = await db.collection('rp_verifications').limit(100).get();
    return {
      items: snap.docs.map((doc) => ({ projectId: doc.id, ...doc.data() })),
    };
  }

  if (!projectId) {
    throw new HttpsError('invalid-argument', 'معرف المجمع السكني مطلوب');
  }
  const projRef = db.collection('rp_projects').doc(projectId);
  const projSnap = await projRef.get();
  if (!projSnap.exists) {
    throw new HttpsError('not-found', 'المجمع السكني غير موجود');
  }
  const pData = projSnap.data() || {};
  const verRef = db.collection('rp_verifications').doc(projectId);

  if (action === 'get') {
    if (!actor.isAdmin) {
      assertOwnerProjectAccess(actor, projectId, pData);
    }
    const vSnap = await verRef.get();
    return {
      projectId,
      verification: vSnap.exists ? vSnap.data() : {
        projectId,
        status: pData.verificationStatus || 'not_submitted',
        documents: [],
        history: [],
      },
    };
  }

  if (action === 'save_draft' || action === 'submit') {
    if (!actor.isAdmin) {
      assertOwnerProjectAccess(actor, projectId, pData);
    }
    const rawDocs = Array.isArray(d.documents) ? d.documents : [];
    const sanitizedDocs = [];
    for (const item of rawDocs) {
      if (!item || typeof item !== 'object') continue;
      const docType = String(item.docType || '').trim();
      const storagePath = String(item.storagePath || '').trim();
      const fileName = String(item.fileName || '').trim();
      if (!VERIFICATION_DOC_TYPES.includes(docType)) {
        throw new HttpsError('invalid-argument', `نوع مستند غير صالح: ${docType}`);
      }
      if (!storagePath || storagePath.startsWith('http') || !storagePath.startsWith(`rp_verifications/${projectId}/`)) {
        throw new HttpsError('invalid-argument', 'يجب رفع مستندات التوثيق إلى مسار التخزين الخاص بالمجمع فقط');
      }
      if (detectContactLeakage(fileName, storagePath).blocked) {
        throw new HttpsError('failed-precondition', 'لا يجوز تضمين بيانات تواصل شخصية في اسم المستند');
      }
      sanitizedDocs.push({
        docId: String(item.docId || db.collection('rp_verifications').doc().id).trim(),
        docType,
        fileName: fileName || docType,
        storagePath,
        status: String(item.status || 'uploaded').trim(),
        uploadedByUid: uid,
        uploadedAtMs: Number(item.uploadedAtMs || Date.now()),
      });
    }
    if (action === 'submit' && sanitizedDocs.length === 0) {
      throw new HttpsError('invalid-argument', 'يجب إرفاق مستند واحد على الأقل قبل تقديم طلب التوثيق');
    }
    const submitNote = String(d.note || '').trim();
    if (detectContactLeakage(submitNote).blocked) {
      throw new HttpsError('failed-precondition', 'لا يجوز تضمين أرقام هاتف أو روابط خارجية في ملاحظات التوثيق');
    }

    const prevSnap = await verRef.get();
    const prevData = prevSnap.exists ? (prevSnap.data() || {}) : {};
    const prevStatus = String(prevData.status || pData.verificationStatus || 'not_submitted');
    const nextStatus = action === 'submit' ? 'under_review' : 'draft';
    const nowMs = Date.now();
    const historyEntry = {
      actorUid: uid,
      actorRole: actor.isAdmin ? 'admin' : 'owner',
      timestampMs: nowMs,
      previousStatus: prevStatus,
      newStatus: nextStatus,
      note: submitNote || (action === 'submit' ? 'تم تقديم طلب التوثيق للمراجعة' : 'تم حفظ مسودة طلب التوثيق'),
      reviewedDocuments: sanitizedDocs.map((x) => x.docType),
    };
    const nextHistory = [...(Array.isArray(prevData.history) ? prevData.history : []), historyEntry];

    await verRef.set({
      projectId,
      projectName: pData.name || projectId,
      ownerUid: pData.ownerUid || uid,
      submittedByUid: uid,
      verificationSource: 'owner_request',
      status: nextStatus,
      documents: sanitizedDocs,
      submitNote,
      reviewNote: prevData.reviewNote || '',
      history: nextHistory,
      updatedAt: FieldValue.serverTimestamp(),
      updatedAtMs: nowMs,
      ...(action === 'submit' ? { submittedAtMs: nowMs } : {}),
    }, { merge: true });

    // Submitting NEVER self-verifies the complex; only Admin approval sets isVerified=true.
    const keepVerified = prevStatus === 'verified' && action === 'save_draft';
    await projRef.set({
      verificationStatus: keepVerified ? 'verified' : nextStatus,
      isVerified: keepVerified,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });

    await writeAudit(db, {
      action: `rp_verification_${action}`,
      actorUid: uid,
      actorRole: actor.isAdmin ? 'admin' : 'owner',
      projectId,
      targetType: 'verification',
      targetId: projectId,
      details: { previousStatus: prevStatus, newStatus: nextStatus, verificationSource: 'owner_request', docsCount: sanitizedDocs.length },
    });

    if (action === 'submit') {
      await emitAdminNotifications(db, {
        title: 'طلب توثيق مجمع سكني جديد',
        body: `تم تقديم طلب توثيق للمجمع (${pData.name || projectId}) مع ${sanitizedDocs.length} مستندات للمراجعة.`,
        type: 'rp_verification_submitted',
        projectId,
        requestId: projectId,
        dedupeKey: `rp_ver_sub_${projectId}_${nowMs}`,
        excludeUid: uid,
      });
    }

    return { projectId, status: nextStatus, documentsCount: sanitizedDocs.length };
  }

  // Admin-only review actions
  const adminActions = {
    start_review: 'under_review',
    request_documents: 'needs_documents',
    approve: 'verified',
    reject: 'rejected',
    suspend: 'suspended',
    expire: 'expired',
  };

  if (Object.prototype.hasOwnProperty.call(adminActions, action)) {
    if (!actor.isAdmin) {
      throw new HttpsError('permission-denied', 'قرارات مراجعة واعتماد توثيق المجمعات محصورة بالمدير الرئيسي فقط');
    }
    const nextStatus = adminActions[action];
    const reviewNote = String(d.note || d.reviewNote || '').trim();
    if (['request_documents', 'reject', 'suspend'].includes(action) && !reviewNote) {
      throw new HttpsError('invalid-argument', 'يرجى توضيح السبب أو المستندات المطلوبة');
    }
    const expiresAtMs = d.expiresAtMs ? Number(d.expiresAtMs) : null;
    const nowMs = Date.now();
    const adminName = String(actor.name || 'الإدارة الرئيسية').trim();
    const isNowVerified = nextStatus === 'verified';

    // Atomic transaction to prevent conflicting concurrent verification updates.
    // Supports BOTH Owner-submitted requests AND Direct Admin Verification (no prior owner request required).
    const txResult = await db.runTransaction(async (tx) => {
      const freshProjSnap = await tx.get(projRef);
      if (!freshProjSnap.exists) {
        throw new HttpsError('not-found', 'المجمع السكني غير موجود');
      }
      const freshProjData = freshProjSnap.data() || {};
      const prevSnap = await tx.get(verRef);
      const prevData = prevSnap.exists ? (prevSnap.data() || {}) : {};
      const prevStatus = String(prevData.status || freshProjData.verificationStatus || 'not_submitted');
      const docs = Array.isArray(prevData.documents) ? prevData.documents : [];
      const hasPriorOwnerRequest = prevSnap.exists && (
        prevData.verificationSource === 'owner_request' ||
        Boolean(prevData.submittedAtMs) ||
        (prevData.submittedByUid && prevData.submittedByUid !== uid)
      );
      const verificationSource = (d.directAdmin === true && !hasPriorOwnerRequest)
        ? 'admin_direct'
        : (hasPriorOwnerRequest ? 'owner_request' : 'admin_direct');

      const reviewedDocuments = Array.isArray(d.reviewedDocuments)
        ? d.reviewedDocuments.map((x) => String(x))
        : docs.map((x) => String(x.docType || ''));

      const defaultNote = verificationSource === 'admin_direct' && action === 'approve'
        ? 'توثيق مباشر معتمد من الإدارة الرئيسية'
        : `تحديث حالة التوثيق إلى ${nextStatus}`;

      const historyEntry = {
        actorUid: uid,
        actorName: adminName,
        actorRole: 'admin',
        source: verificationSource,
        timestampMs: nowMs,
        previousStatus: prevStatus,
        newStatus: nextStatus,
        note: reviewNote || defaultNote,
        reviewedDocuments,
      };
      const nextHistory = [...(Array.isArray(prevData.history) ? prevData.history : []), historyEntry];

      tx.set(verRef, {
        projectId,
        projectName: freshProjData.name || projectId,
        ownerUid: freshProjData.ownerUid || prevData.ownerUid || '',
        verificationSource,
        status: nextStatus,
        documents: docs,
        reviewNote: reviewNote || (verificationSource === 'admin_direct' && action === 'approve' ? defaultNote : ''),
        reviewedByAdminUid: uid,
        reviewedByAdminName: adminName,
        reviewedAtMs: nowMs,
        expiresAtMs: isNowVerified ? expiresAtMs : null,
        history: nextHistory,
        updatedAt: FieldValue.serverTimestamp(),
        updatedAtMs: nowMs,
      }, { merge: true });

      tx.set(projRef, {
        verificationStatus: nextStatus,
        isVerified: isNowVerified,
        legalDocsVerified: isNowVerified,
        verificationSource,
        verificationNote: reviewNote || (verificationSource === 'admin_direct' && action === 'approve' ? defaultNote : ''),
        verificationReviewedByUid: uid,
        verificationReviewedByName: adminName,
        verificationReviewedAtMs: nowMs,
        verificationExpiresAtMs: isNowVerified ? expiresAtMs : null,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });

      return {
        prevStatus,
        verificationSource,
        reviewedDocumentsCount: reviewedDocuments.length,
        recipientUid: prevData.submittedByUid || freshProjData.ownerUid || '',
        projectName: freshProjData.name || projectId,
      };
    });

    await writeAudit(db, {
      action: `rp_verification_${action}`,
      actorUid: uid,
      actorRole: 'admin',
      projectId,
      targetType: 'verification',
      targetId: projectId,
      details: {
        previousStatus: txResult.prevStatus,
        newStatus: nextStatus,
        verificationSource: txResult.verificationSource,
        actorName: adminName,
        note: reviewNote,
        reviewedDocumentsCount: txResult.reviewedDocumentsCount,
        timestampMs: nowMs,
      },
    });

    if (txResult.recipientUid && txResult.recipientUid !== uid) {
      const titles = {
        under_review: 'بدء مراجعة توثيق المجمع السكني',
        needs_documents: 'مطلوب استكمال مستندات توثيق المجمع',
        verified: 'تم اعتماد توثيق المجمع السكني',
        rejected: 'تم رفض طلب توثيق المجمع السكني',
        suspended: 'تم إيقاف توثيق المجمع السكني',
        expired: 'انتهت صلاحية توثيق المجمع السكني',
      };
      await emitNotificationSafe(db, {
        recipientUid: txResult.recipientUid,
        targetRole: 'owner',
        title: titles[nextStatus] || 'تحديث حالة توثيق المجمع',
        body: reviewNote
          ? `${txResult.projectName}: ${reviewNote}`
          : `تم تحديث حالة توثيق المجمع ${txResult.projectName}.`,
        type: `rp_verification_${nextStatus}`,
        projectId,
        requestId: projectId,
        dedupeKey: `rp_ver_${nextStatus}_${projectId}_${nowMs}`,
      });
    }

    return {
      projectId,
      status: nextStatus,
      isVerified: isNowVerified,
      verificationSource: txResult.verificationSource,
      reviewedByAdminUid: uid,
      reviewedByAdminName: adminName,
      reviewedAtMs: nowMs,
    };
  }

  throw new HttpsError('invalid-argument', `إجراء التوثيق غير مدعوم: ${action}`);
}

exports.rpManageVerification = onCall((req) => rpManageVerificationCore(req));

exports.rpSendAppointmentReminders = onSchedule(
  { schedule: 'every 15 minutes', timeZone: 'Asia/Baghdad', maxInstances: 1 },
  async () => {
    await rpSendAppointmentRemindersCore();
  }
);

// Export core functions for direct Emulator integration testing
exports._rpSaveProjectCore = rpSaveProjectCore;
exports._rpAssignProjectRoleCore = rpAssignProjectRoleCore;
exports._rpSaveStructureCore = rpSaveStructureCore;
exports._rpSubmitMediationRequestCore = rpSubmitMediationRequestCore;
exports._rpSendMediationMessageCore = rpSendMediationMessageCore;
exports._rpManageOfferCore = rpManageOfferCore;
exports._rpManageReservationCore = rpManageReservationCore;
exports._rpManageSaleAndCommissionCore = rpManageSaleAndCommissionCore;
exports._rpManageDocumentAndComplaintCore = rpManageDocumentAndComplaintCore;
exports._rpGetDashboardMetricsAndReportsCore = rpGetDashboardMetricsAndReportsCore;
exports._rpManageAppointmentCore = rpManageAppointmentCore;
exports._rpSendAppointmentRemindersCore = rpSendAppointmentRemindersCore;
exports._rpManageBannerCore = rpManageBannerCore;
exports._rpSaveSalesCenterSettingsCore = rpSaveSalesCenterSettingsCore;
exports._rpManageVerificationCore = rpManageVerificationCore;
