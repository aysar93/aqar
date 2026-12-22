'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { randomBytes } = require('node:crypto');
const policy = require('./representative_policy');

const db = getFirestore();

function fail(message, details) {
  throw new HttpsError('failed-precondition', message, details);
}

function deny(message) {
  throw new HttpsError('permission-denied', message);
}

function reqText(v, max = 500, label = 'بيانات غير مكتملة') {
  if (typeof v !== 'string' || !v.trim() || v.trim().length > max) fail(label);
  return v.trim();
}

function optText(v, max = 1000) {
  if (v === undefined || v === null) return '';
  if (typeof v !== 'string') return '';
  return v.trim().slice(0, max);
}

function reqId(v, label = 'معرف غير صالح') {
  const s = reqText(v, 128, label);
  if (s.includes('/')) fail(label);
  return s;
}

async function loadActor(request, tx) {
  if (!request.auth || request.auth.token?.firebase?.sign_in_provider === 'anonymous') {
    throw new HttpsError('unauthenticated', 'يرجى تسجيل الدخول أولاً');
  }
  const ref = db.doc(`users/${request.auth.uid}`);
  const snap = await (tx ? tx.get(ref) : ref.get());
  const user = snap.data();
  if (!user || user.isBlocked === true) deny('الحساب غير متاح أو محظور');
  return { ...user, uid: request.auth.uid };
}

function isAdminUser(u) {
  return u?.isAdmin === true;
}

function isFinanceAdminUser(u) {
  return u?.isAdmin === true || u?.canManageRepresentativeFinance === true;
}

async function persistDeniedAudit(entry) {
  try {
    await writeAudit(null, {
      actorUid: entry.actorUid || 'unknown',
      actorName: entry.actorName || '',
      actorRole: entry.actorRole || 'admin',
      category: 'security',
      action: entry.action || 'admin_action_denied',
      entityType: entry.entityType || 'representative',
      entityId: entry.entityId || 'unknown',
      oldValue: entry.oldValue ?? null,
      newValue: entry.newValue ?? null,
      reason: entry.reason || 'رفض إجراء غير مصرح',
    });
  } catch (_) {
    // Non-blocking audit persistence; primary error still throws
  }
}

async function loadSettings(tx) {
  const ref = db.doc('representative_settings/config');
  const snap = await (tx ? tx.get(ref) : ref.get());
  const data = snap.exists ? snap.data() : {};
  return {
    ...policy.DEFAULT_SETTINGS,
    ...data,
    commissionRates: {
      ...policy.DEFAULT_COMMISSION_RATES,
      ...(data?.commissionRates || {}),
    },
  };
}

function generateRepCode() {
  const alphabet = policy.SHORT_CODE_ALPHABET;
  const bytes = randomBytes(5);
  let out = 'R-';
  for (let i = 0; i < 5; i++) out += alphabet[bytes[i] % alphabet.length];
  return out;
}

function actorDisplayName(user) {
  return String(user?.name || user?.displayName || user?.userName || user?.email || user?.uid || 'مدير النظام').trim().slice(0, 120);
}

function writeAudit(tx, entry) {
  const ref = db.collection('representative_audit_logs').doc();
  const payload = {
    auditId: ref.id,
    actorUid: entry.actorUid,
    actorName: entry.actorName || '',
    actorRole: entry.actorRole || 'system',
    category: entry.category || 'general',
    action: entry.action,
    entityType: entry.entityType,
    entityId: entry.entityId,
    oldValue: entry.oldValue ?? null,
    newValue: entry.newValue ?? null,
    reason: entry.reason || '',
    requestId: entry.requestId || ref.id,
    timestamp: FieldValue.serverTimestamp(),
    timestampMs: Date.now(),
  };
  if (tx) tx.create(ref, payload);
  else return ref.set(payload);
}

function enqueueNotification(tx, { userId, title, message, type, extra = {}, deterministicId = null }) {
  if (!userId || typeof userId !== 'string') return;
  const ref = deterministicId
    ? db.doc(`notifications/${deterministicId}`)
    : db.collection('notifications').doc();
  const doc = {
    notificationId: ref.id,
    userId,
    title,
    message,
    type,
    target: 'user',
    deliveryType: 'external',
    isRead: false,
    readBy: [],
    createdAt: FieldValue.serverTimestamp(),
    ...extra,
  };
  if (tx) tx.set(ref, doc, { merge: false });
  else return ref.set(doc);
}

async function seedDefaultsIfNeeded() {
  const settingsRef = db.doc('representative_settings/config');
  const sSnap = await settingsRef.get();
  if (!sSnap.exists) {
    await settingsRef.set({
      ...policy.DEFAULT_SETTINGS,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  }
  const areasSnap = await db.collection('representative_areas').limit(1).get();
  if (areasSnap.empty) {
    const batch = db.batch();
    for (const area of policy.DEFAULT_AREAS) {
      batch.set(db.doc(`representative_areas/${area.id}`), {
        areaId: area.id,
        nameAr: area.nameAr,
        nameEn: area.nameEn,
        active: area.active,
        assignedRepIds: [],
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }
}

// ============================================================================
// 1. REPRESENTATIVE ROLE & LIFECYCLE MANAGEMENT (ADMIN ONLY)
// ============================================================================

exports.promoteUserToRepresentative = onCall(async r => {
  const pre = await loadActor(r);
  if (!isAdminUser(pre)) {
    await persistDeniedAudit({
      actorUid: pre.uid,
      actorName: actorDisplayName(pre),
      actorRole: 'user',
      action: 'rep_promote_unauthorized_denied',
      entityType: 'representative',
      entityId: String(r.data?.userId || 'unknown'),
      reason: 'محاولة ترقية مندوب دون صلاحية إدارة',
    });
    deny('صلاحية الإدارة مطلوبة لترقية مندوب');
  }

  const targetUid = reqId(r.data?.userId, 'معرف المستخدم مطلوب');
  if (targetUid === pre.uid) {
    await persistDeniedAudit({
      actorUid: pre.uid,
      actorName: actorDisplayName(pre),
      action: 'rep_self_promote_denied',
      entityType: 'representative',
      entityId: targetUid,
      reason: 'محاولة المدير ترقية حسابه الشخصي إلى مندوب',
    });
    deny('لا يمكن للمدير ترقية حسابه الشخصي إلى مندوب');
  }
  const assignedAreas = Array.isArray(r.data?.assignedAreas)
    ? r.data.assignedAreas.map(a => String(a).trim()).filter(Boolean).slice(0, 20)
    : [];
  const monthlyTarget = Number.isInteger(r.data?.monthlyTarget) && r.data.monthlyTarget > 0 && r.data.monthlyTarget <= 1000
    ? r.data.monthlyTarget
    : null;
  const commissionPlan = optText(r.data?.commissionPlan, 100) || 'standard_v1';
  const notes = optText(r.data?.notes, 500);

  await seedDefaultsIfNeeded();

  // Pick a unique short referral code (R-XXXXX) never used before
  let repCode = null;
  for (let attempt = 0; attempt < 12; attempt++) {
    const candidate = generateRepCode();
    const [existing, reserved] = await Promise.all([
      db.collection('representatives').where('representativeCode', '==', candidate).limit(1).get(),
      db.doc(`representative_codes/${candidate}`).get(),
    ]);
    if (existing.empty && !reserved.exists) {
      repCode = candidate;
      break;
    }
  }
  if (!repCode) fail('تعذر توليد كود إحالة فريد؛ أعد المحاولة');

  const nowMs = Date.now();
  const monthKey = policy.monthKeyFromMs(nowMs);
  let finalCode = repCode;
  const governorate = optText(r.data?.governorate, 80) || 'الأنبار';
  const primaryArea = optText(r.data?.primaryArea, 80) || (assignedAreas[0] || '');
  const secondaryAreas = Array.isArray(r.data?.secondaryAreas)
    ? r.data.secondaryAreas.map(a => String(a).trim()).filter(a => a && a !== primaryArea).slice(0, 15)
    : assignedAreas.filter(a => a !== primaryArea);
  const workScope = optText(r.data?.workScope, 300);
  const initialStatus = r.data?.status === 'pending_activation' ? 'pending_activation' : 'active';
  const fromJoinRequest = r.data?.fromJoinRequest === true;
  let deniedOutcome = null;

  await db.runTransaction(async tx => {
    const adminUser = await loadActor(r, tx);
    if (!isAdminUser(adminUser)) {
      deniedOutcome = {
        actorUid: adminUser.uid,
        actorName: actorDisplayName(adminUser),
        actorRole: 'user',
        action: 'rep_promote_unauthorized_denied',
        entityType: 'representative',
        entityId: targetUid,
        reason: 'صلاحية الإدارة مطلوبة',
        message: 'صلاحية الإدارة مطلوبة',
      };
      return;
    }
    if (targetUid === adminUser.uid) {
      deniedOutcome = {
        actorUid: adminUser.uid,
        actorName: actorDisplayName(adminUser),
        action: 'rep_self_promote_denied',
        entityType: 'representative',
        entityId: targetUid,
        reason: 'محاولة المدير ترقية حسابه الشخصي إلى مندوب',
        message: 'لا يمكن للمدير ترقية حسابه الشخصي إلى مندوب',
      };
      return;
    }
    const settings = await loadSettings(tx);
    const userRef = db.doc(`users/${targetUid}`);
    const userSnap = await tx.get(userRef);
    const targetUser = userSnap.data();
    if (!targetUser || targetUser.isBlocked === true) fail('المستخدم غير موجود أو محظور');
    if (targetUser.isAdmin === true) {
      deniedOutcome = {
        actorUid: adminUser.uid,
        actorName: actorDisplayName(adminUser),
        action: 'rep_promote_admin_target_denied',
        entityType: 'representative',
        entityId: targetUid,
        reason: 'محاولة تحويل حساب مدير آخر إلى مندوب',
        message: 'حسابات الإدارة محمية ولا يمكن تحويل حساب مدير إلى مندوب',
      };
      return;
    }

    const appRef = db.doc(`representative_applications/${targetUid}`);
    const appSnap = fromJoinRequest ? await tx.get(appRef) : null;
    if (fromJoinRequest) {
      if (!appSnap.exists) fail('طلب الانضمام غير موجود');
      const appStatus = String(appSnap.data()?.status || '');
      if (appStatus !== 'pending') {
        fail('تم البت في طلب الانضمام مسبقاً ولا يمكن الموافقة عليه الآن');
      }
    }

    const repRef = db.doc(`representatives/${targetUid}`);
    const repSnap = await tx.get(repRef);
    const existingRep = repSnap.exists ? repSnap.data() : null;
    if (existingRep && existingRep.status === 'active') {
      fail('هذا المستخدم مفعّل كمندوب بالفعل');
    }

    finalCode = existingRep?.representativeCode || repCode;
    const effectiveTarget = monthlyTarget ?? existingRep?.monthlyTarget ?? settings.defaultMonthlyTarget;
    const referralLink = `${settings.referralBaseUrl}?code=${finalCode}`;
    const resolvedAreas = [...new Set([primaryArea, ...secondaryAreas, ...assignedAreas].filter(Boolean))];
    const areaRefs = resolvedAreas.map(a => db.doc(`representative_areas/${a.toLowerCase()}`));
    const areaSnaps = await Promise.all(areaRefs.map(ref => tx.get(ref)));

    const repDoc = {
      uid: targetUid,
      displayName: targetUser.name || targetUser.displayName || targetUser.userName || 'مندوب',
      phone: targetUser.phone || targetUser.phoneNumber || '',
      email: targetUser.email || '',
      photoUrl: targetUser.photoUrl || targetUser.photoURL || '',
      shortId: finalCode,
      representativeCode: finalCode,
      legacyCodes: Array.isArray(existingRep?.legacyCodes) ? existingRep.legacyCodes : [],
      referralLink,
      status: initialStatus,
      governorate: existingRep?.governorate || governorate,
      primaryArea: primaryArea || existingRep?.primaryArea || '',
      secondaryAreas,
      assignedAreas: resolvedAreas,
      workScope: workScope || existingRep?.workScope || '',
      startedAt: existingRep?.startedAt || FieldValue.serverTimestamp(),
      startedAtMs: existingRep?.startedAtMs || nowMs,
      monthlyTarget: effectiveTarget,
      commissionPlan,
      notes,
      stats: existingRep?.stats || {
        linkClicks: 0,
        referralSignups: 0,
        leadsCount: 0,
        visitsCount: 0,
        publishedCount: 0,
      },
      createdBy: existingRep?.createdBy || adminUser.uid,
      promotedBy: adminUser.uid,
      createdAt: existingRep?.createdAt || FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };

    const targetRef = db.doc(`representative_targets/${targetUid}_${monthKey}`);
    const targetSnap = await tx.get(targetRef);

    // Reserve code permanently so it is NEVER reused even if terminated
    tx.set(db.doc(`representative_codes/${finalCode}`), {
      code: finalCode,
      uid: targetUid,
      createdAt: FieldValue.serverTimestamp(),
    }, { merge: true });

    // Preserve ALL existing user fields; never create a second Auth user or grant isAdmin
    tx.set(repRef, repDoc, { merge: true });
    tx.update(userRef, {
      isRepresentative: true,
      representativeCode: finalCode,
      representativeStatus: initialStatus,
      updatedAt: FieldValue.serverTimestamp(),
    });

    for (let i = 0; i < areaSnaps.length; i++) {
      const aSnap = areaSnaps[i];
      if (!aSnap.exists) continue;
      const aData = aSnap.data() || {};
      const nextAssigned = [...new Set([...(Array.isArray(aData.assignedRepIds) ? aData.assignedRepIds : []), targetUid])];
      tx.update(aSnap.ref, {
        assignedRepIds: nextAssigned,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    if (!targetSnap.exists) {
      tx.set(targetRef, {
        targetId: `${targetUid}_${monthKey}`,
        representativeId: targetUid,
        monthKey,
        monthlyTarget: effectiveTarget,
        publishedCount: 0,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    } else {
      tx.update(targetRef, {
        monthlyTarget: effectiveTarget,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    writeAudit(tx, {
      actorUid: adminUser.uid,
      actorName: actorDisplayName(adminUser),
      actorRole: 'admin',
      category: 'profile',
      action: existingRep ? 'rep_reactivated_via_promote' : 'rep_promoted',
      entityType: 'representative',
      entityId: targetUid,
      oldValue: existingRep ? { status: existingRep.status } : null,
      newValue: { status: initialStatus, representativeCode: finalCode, assignedAreas: repDoc.assignedAreas, monthlyTarget: effectiveTarget },
      reason: notes || 'ترقية مستخدم إلى مندوب',
    });

    enqueueNotification(tx, {
      userId: targetUid,
      title: 'تم تفعيل حسابك كمندوب',
      message: `مبارك! تمت ترقيتك إلى مندوب معتمد في عقارات الانبار بكود الإحالة ${finalCode}.`,
      type: 'representative_promoted',
      extra: { representativeCode: finalCode },
    });

    if (fromJoinRequest && appSnap?.exists) {
      tx.update(appRef, {
        status: 'approved',
        reviewedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
  });

  if (deniedOutcome) {
    await persistDeniedAudit(deniedOutcome);
    deny(deniedOutcome.message);
  }

  return { ok: true, uid: targetUid, representativeCode: finalCode };
});

exports.rejectRepresentativeApplication = onCall(async r => {
  const applicantUid = reqId(r.data?.userId, 'معرف المتقدم مطلوب');
  const reason = optText(r.data?.reason, 500);
  let result = null;

  await db.runTransaction(async tx => {
    const adminUser = await loadActor(r, tx);
    if (!isAdminUser(adminUser)) {
      deny('صلاحية الإدارة مطلوبة لرفض طلب الانضمام');
    }

    const appRef = db.doc(`representative_applications/${applicantUid}`);
    const repRef = db.doc(`representatives/${applicantUid}`);
    const userRef = db.doc(`users/${applicantUid}`);
    const [appSnap, repSnap, userSnap] = await Promise.all([
      tx.get(appRef),
      tx.get(repRef),
      tx.get(userRef),
    ]);

    if (!appSnap.exists) {
      fail('طلب الانضمام غير موجود');
    }

    const appData = appSnap.data() || {};
    const prevStatus = String(appData.status || 'pending');
    const targetUser = userSnap.exists ? userSnap.data() : null;
    const existingRep = repSnap.exists ? repSnap.data() : null;

    if (prevStatus === 'rejected') {
      fail('تم رفض هذا الطلب مسبقاً');
    }
    if (
      prevStatus === 'approved' ||
      existingRep?.status === 'active' ||
      targetUser?.isRepresentative === true
    ) {
      fail('تمت الموافقة على هذا المتقدم كمندوب بالفعل ولا يمكن رفض الطلب');
    }
    if (prevStatus !== 'pending') {
      fail('لا يمكن رفض طلب الانضمام في هذه الحالة');
    }

    const reviewerName = actorDisplayName(adminUser);
    tx.update(appRef, {
      status: 'rejected',
      rejectionReason: reason,
      reviewedAt: FieldValue.serverTimestamp(),
      reviewedByUid: adminUser.uid,
      reviewedByName: reviewerName,
      updatedAt: FieldValue.serverTimestamp(),
    });

    writeAudit(tx, {
      actorUid: adminUser.uid,
      actorName: reviewerName,
      actorRole: 'admin',
      category: 'application',
      action: 'rep_application_rejected',
      entityType: 'representative_application',
      entityId: applicantUid,
      oldValue: { status: prevStatus },
      newValue: {
        status: 'rejected',
        rejectionReason: reason,
        reviewedByUid: adminUser.uid,
      },
      reason: reason || 'رفض طلب الانضمام كمندوب',
    });

    enqueueNotification(tx, {
      userId: applicantUid,
      title: 'تحديث بخصوص طلب الانضمام كمندوب',
      message: reason
        ? `نعتذر، تم رفض طلب انضمامك كمندوب. السبب: ${reason}`
        : 'نعتذر، تم رفض طلب انضمامك كمندوب حالياً. يمكنك مراجعة بياناتك وإعادة التقديم لاحقاً.',
      type: 'representative_application_rejected',
      extra: {
        applicationId: applicantUid,
        rejectionReason: reason,
      },
    });

    result = {
      ok: true,
      userId: applicantUid,
      previousStatus: prevStatus,
      status: 'rejected',
      rejectionReason: reason,
      reviewedByUid: adminUser.uid,
    };
  });

  return result;
});

exports.updateRepresentative = onCall(async r => {
  const repUid = reqId(r.data?.representativeId || r.data?.userId, 'معرف المندوب مطلوب');
  const nextStatus = r.data?.status !== undefined ? String(r.data.status).trim() : null;
  if (nextStatus !== null && !policy.REP_STATUSES.includes(nextStatus)) {
    fail('حالة المندوب غير صالحة');
  }
  const reason = optText(r.data?.reason, 500);
  let deniedOutcome = null;

  await db.runTransaction(async tx => {
    const adminUser = await loadActor(r, tx);
    if (!isAdminUser(adminUser)) {
      deniedOutcome = {
        actorUid: adminUser.uid,
        actorName: actorDisplayName(adminUser),
        actorRole: 'user',
        action: 'rep_update_unauthorized_denied',
        entityType: 'representative',
        entityId: repUid,
        reason: 'محاولة تعديل مندوب دون صلاحية إدارة',
        message: 'صلاحية الإدارة مطلوبة',
      };
      return;
    }
    if (repUid === adminUser.uid) {
      deniedOutcome = {
        actorUid: adminUser.uid,
        actorName: actorDisplayName(adminUser),
        action: 'rep_self_update_denied',
        entityType: 'representative',
        entityId: repUid,
        reason: 'محاولة المدير تعديل بياناته أو حالته كمندوب بنفسه',
        message: 'لا يمكن للمدير تعديل ملفه أو صلاحياته كمندوب بنفسه',
      };
      return;
    }

    const repRef = db.doc(`representatives/${repUid}`);
    const userRef = db.doc(`users/${repUid}`);
    const [repSnap, userSnap] = await Promise.all([tx.get(repRef), tx.get(userRef)]);
    if (!repSnap.exists) fail('ملف المندوب غير موجود');
    if (userSnap.exists && userSnap.data()?.isAdmin === true) {
      deniedOutcome = {
        actorUid: adminUser.uid,
        actorName: actorDisplayName(adminUser),
        action: 'rep_update_admin_target_denied',
        entityType: 'representative',
        entityId: repUid,
        reason: 'محاولة تعديل حساب مدير عبر إدارة المندوبين',
        message: 'حسابات الإدارة محمية ولا يمكن تعديلها عبر مسار المندوبين',
      };
      return;
    }
    const prev = repSnap.data();

    const patch = { updatedAt: FieldValue.serverTimestamp(), updatedBy: adminUser.uid };
    const oldSnapshot = {
      status: prev.status,
      displayName: prev.displayName || '',
      phone: prev.phone || '',
      email: prev.email || '',
      photoUrl: prev.photoUrl || '',
      governorate: prev.governorate || 'الأنبار',
      primaryArea: prev.primaryArea || '',
      secondaryAreas: prev.secondaryAreas || [],
      assignedAreas: prev.assignedAreas || [],
      workScope: prev.workScope || '',
      monthlyTarget: prev.monthlyTarget,
    };
    if (nextStatus !== null) patch.status = nextStatus;
    if (typeof r.data?.displayName === 'string' && r.data.displayName.trim()) {
      patch.displayName = r.data.displayName.trim().slice(0, 120);
    }
    if (typeof r.data?.phone === 'string') {
      const rawPhone = r.data.phone.trim();
      if (rawPhone) {
        const normPhone = policy.normalizeIraqiPhone(rawPhone);
        if (!normPhone) fail('رقم الهاتف غير صالح (يجب أن يكون رقماً عراقياً صحيحاً)');
        patch.phone = rawPhone.slice(0, 30);
        patch.phoneNormalized = normPhone;
      }
    }
    if (typeof r.data?.email === 'string') {
      patch.email = r.data.email.trim().slice(0, 160);
    }
    if (typeof r.data?.photoUrl === 'string') {
      const url = r.data.photoUrl.trim().slice(0, 600);
      if (!url || /^https?:\/\//i.test(url)) patch.photoUrl = url;
    }
    if (typeof r.data?.governorate === 'string' && r.data.governorate.trim()) {
      patch.governorate = r.data.governorate.trim().slice(0, 80);
    }
    if (typeof r.data?.workScope === 'string') {
      patch.workScope = r.data.workScope.trim().slice(0, 300);
    }
    if (typeof r.data?.primaryArea === 'string') {
      patch.primaryArea = r.data.primaryArea.trim().slice(0, 80);
    }
    if (Array.isArray(r.data?.secondaryAreas)) {
      const pArea = patch.primaryArea !== undefined ? patch.primaryArea : (prev.primaryArea || '');
      patch.secondaryAreas = [...new Set(r.data.secondaryAreas.map(a => String(a).trim()).filter(a => a && a !== pArea))].slice(0, 15);
    }
    if (Array.isArray(r.data?.assignedAreas)) {
      const cleanedAreas = [...new Set(r.data.assignedAreas.map(a => String(a).trim()).filter(Boolean))].slice(0, 20);
      patch.assignedAreas = cleanedAreas;
      if (patch.primaryArea === undefined && cleanedAreas.length > 0 && !prev.primaryArea) {
        patch.primaryArea = cleanedAreas[0];
      }
    } else if (patch.primaryArea !== undefined || patch.secondaryAreas !== undefined) {
      const pArea = patch.primaryArea !== undefined ? patch.primaryArea : (prev.primaryArea || '');
      const sAreas = patch.secondaryAreas !== undefined ? patch.secondaryAreas : (prev.secondaryAreas || []);
      patch.assignedAreas = [...new Set([pArea, ...sAreas].filter(Boolean))];
    }
    if (Number.isInteger(r.data?.monthlyTarget) && r.data.monthlyTarget > 0 && r.data.monthlyTarget <= 1000) {
      patch.monthlyTarget = r.data.monthlyTarget;
    }
    if (typeof r.data?.commissionPlan === 'string' && r.data.commissionPlan.trim()) {
      patch.commissionPlan = r.data.commissionPlan.trim().slice(0, 100);
    }
    if (typeof r.data?.notes === 'string') {
      patch.notes = r.data.notes.trim().slice(0, 500);
    }

    const monthKey = policy.monthKeyFromMs();
    const targetRef = db.doc(`representative_targets/${repUid}_${monthKey}`);
    const targetSnap = patch.monthlyTarget !== undefined ? await tx.get(targetRef) : null;

    // Section 9: Synchronize representative_areas.assignedRepIds whenever assignedAreas or status='terminated' changes
    const prevAreaIds = Array.isArray(prev.assignedAreas)
      ? prev.assignedAreas.map(a => String(a).trim().toLowerCase()).filter(Boolean)
      : [];
    const nextAreaIds = nextStatus === 'terminated'
      ? []
      : (patch.assignedAreas !== undefined
          ? patch.assignedAreas.map(a => String(a).trim().toLowerCase()).filter(Boolean)
          : prevAreaIds);
    const affectedAreaIds = (patch.assignedAreas !== undefined || nextStatus === 'terminated')
      ? [...new Set([...prevAreaIds, ...nextAreaIds])]
      : [];
    const affectedAreaSnaps = await Promise.all(
      affectedAreaIds.map(aid => tx.get(db.doc(`representative_areas/${aid}`))),
    );

    tx.update(repRef, patch);

    for (let i = 0; i < affectedAreaIds.length; i++) {
      const aid = affectedAreaIds[i];
      const aSnap = affectedAreaSnaps[i];
      if (!aSnap.exists) continue;
      const aData = aSnap.data() || {};
      const curSet = new Set(Array.isArray(aData.assignedRepIds) ? aData.assignedRepIds : []);
      if (nextAreaIds.includes(aid)) curSet.add(repUid);
      else curSet.delete(repUid);
      const areaPatch = {
        assignedRepIds: [...curSet],
        updatedAt: FieldValue.serverTimestamp(),
      };
      if (!nextAreaIds.includes(aid) && aData.primaryRepId === repUid) {
        areaPatch.primaryRepId = '';
      }
      tx.update(aSnap.ref, areaPatch);
    }

    if (nextStatus !== null) {
      // Terminated: restore regular user access, hide rep dashboard, keep ALL historical records & UID!
      tx.update(userRef, {
        isRepresentative: nextStatus !== 'terminated',
        representativeStatus: nextStatus,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    if (patch.monthlyTarget !== undefined) {
      if (targetSnap && targetSnap.exists) {
        tx.update(targetRef, { monthlyTarget: patch.monthlyTarget, updatedAt: FieldValue.serverTimestamp() });
      } else {
        tx.set(targetRef, {
          targetId: `${repUid}_${monthKey}`,
          representativeId: repUid,
          monthKey,
          monthlyTarget: patch.monthlyTarget,
          publishedCount: 0,
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
    }

    writeAudit(tx, {
      actorUid: adminUser.uid,
      actorName: actorDisplayName(adminUser),
      actorRole: 'admin',
      category: 'profile',
      action: nextStatus ? `rep_status_${nextStatus}` : 'rep_updated',
      entityType: 'representative',
      entityId: repUid,
      oldValue: oldSnapshot,
      newValue: patch,
      reason: reason || 'تحديث بيانات المندوب',
    });

    if (nextStatus && nextStatus !== prev.status) {
      const msgMap = {
        active: 'تمت إعادة تفعيل حسابك كمندوب في عقارات الانبار.',
        suspended: `تم إيقاف حسابك كمندوب مؤقتاً${reason ? `: ${reason}` : ''}. جميع عمولاتك وسجلاتك محفوظة.`,
        inactive: 'تم تحويل حالة حساب المندوب إلى غير نشط.',
        terminated: `تم إنهاء صفة المندوب وإعادة حسابك كمستخدم عادي${reason ? `: ${reason}` : ''}. سجلاتك التاريخية محفوظة.`,
      };
      enqueueNotification(tx, {
        userId: repUid,
        title: 'تحديث حالة المندوب',
        message: msgMap[nextStatus] || 'تم تحديث حالة حسابك كمندوب.',
        type: `representative_${nextStatus}`,
      });
    }
  });

  if (deniedOutcome) {
    await persistDeniedAudit(deniedOutcome);
    deny(deniedOutcome.message);
  }

  return { ok: true };
});

exports.manageRepresentativeArea = onCall(async r => {
  const action = reqText(r.data?.action, 32);
  if (!['upsert', 'toggle', 'assign', 'delete'].includes(action)) fail('إجراء منطقة غير صالح');
  const areaId = reqId(r.data?.areaId, 'معرف المنطقة مطلوب').toLowerCase();
  const reason = optText(r.data?.reason, 400);

  // Pre-check historical links if attempting hard delete
  if (action === 'delete') {
    const [leadLinks, repLinks] = await Promise.all([
      db.collection('representative_leads').where('areaId', '==', areaId).limit(1).get(),
      db.collection('representatives').where('assignedAreas', 'array-contains', areaId).limit(1).get(),
    ]);
    if (!leadLinks.empty || !repLinks.empty) {
      fail('لا يمكن حذف منطقة مرتبطة بمندوبين أو عملاء تاريخيين؛ يمكنك إيقافها بدلاً من الحذف');
    }
  }

  await db.runTransaction(async tx => {
    const adminUser = await loadActor(r, tx);
    if (!isAdminUser(adminUser)) deny('صلاحية الإدارة مطلوبة');
    const ref = db.doc(`representative_areas/${areaId}`);
    const snap = await tx.get(ref);
    const prev = snap.exists ? snap.data() : null;
    const nowMs = Date.now();
    const prevHistory = Array.isArray(prev?.history) ? prev.history.slice(-19) : [];
    const historyEntry = {
      action,
      actorUid: adminUser.uid,
      actorName: actorDisplayName(adminUser),
      reason: reason || `area_${action}`,
      timestampMs: nowMs,
    };

    if (action === 'delete') {
      if (!prev) fail('المنطقة غير موجودة');
      tx.delete(ref);
    } else if (action === 'upsert') {
      const nameAr = reqText(r.data?.nameAr, 100, 'اسم المنطقة بالعربية مطلوب');
      const nameEn = optText(r.data?.nameEn, 100);
      const governorate = optText(r.data?.governorate, 80) || prev?.governorate || 'الأنبار';
      const active = r.data?.active !== false;
      const primaryRepId = r.data?.primaryRepId !== undefined
        ? optText(r.data.primaryRepId, 128)
        : (prev?.primaryRepId || '');
      const assignedRepIds = Array.isArray(r.data?.assignedRepIds)
        ? [...new Set([primaryRepId, ...r.data.assignedRepIds.map(x => String(x).trim())].filter(Boolean))]
        : (prev?.assignedRepIds || []);
      tx.set(ref, {
        areaId,
        nameAr,
        nameEn,
        governorate,
        active,
        primaryRepId,
        assignedRepIds,
        history: [...prevHistory, historyEntry],
        createdAt: prev?.createdAt || FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        updatedAtMs: nowMs,
      }, { merge: true });
    } else if (action === 'toggle') {
      if (!prev) fail('المنطقة غير موجودة');
      tx.update(ref, {
        active: r.data?.active === true,
        history: [...prevHistory, historyEntry],
        updatedAt: FieldValue.serverTimestamp(),
        updatedAtMs: nowMs,
      });
    } else if (action === 'assign') {
      if (!prev) fail('المنطقة غير موجودة');
      const primaryRepId = optText(r.data?.primaryRepId, 128);
      const assignedRepIds = Array.isArray(r.data?.assignedRepIds)
        ? [...new Set([primaryRepId, ...r.data.assignedRepIds.map(x => String(x).trim())].filter(Boolean))]
        : (primaryRepId ? [primaryRepId] : []);

      // Sync affected representatives' assignedAreas (NEVER alters historical referrals/commissions!)
      const prevReps = Array.isArray(prev.assignedRepIds) ? prev.assignedRepIds : [];
      const affected = [...new Set([...prevReps, ...assignedRepIds])];
      const repSnaps = await Promise.all(affected.map(uid => tx.get(db.doc(`representatives/${uid}`))));

      tx.update(ref, {
        primaryRepId,
        assignedRepIds,
        history: [...prevHistory, { ...historyEntry, primaryRepId, assignedRepIds }],
        updatedAt: FieldValue.serverTimestamp(),
        updatedAtMs: nowMs,
      });

      for (let i = 0; i < affected.length; i++) {
        const uid = affected[i];
        const repSnap = repSnaps[i];
        if (!repSnap.exists) continue;
        const repData = repSnap.data();
        const curAreas = new Set(Array.isArray(repData.assignedAreas) ? repData.assignedAreas : []);
        if (assignedRepIds.includes(uid)) curAreas.add(areaId);
        else curAreas.delete(areaId);
        const nextAreas = [...curAreas];
        const nextPrimary = uid === primaryRepId
          ? areaId
          : (repData.primaryArea === areaId && !assignedRepIds.includes(uid)
              ? (nextAreas[0] || '')
              : (repData.primaryArea || nextAreas[0] || ''));
        tx.update(repSnap.ref, {
          assignedAreas: nextAreas,
          primaryArea: nextPrimary,
          secondaryAreas: nextAreas.filter(a => a !== nextPrimary),
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
    }

    writeAudit(tx, {
      actorUid: adminUser.uid,
      actorName: actorDisplayName(adminUser),
      actorRole: 'admin',
      category: 'area',
      action: `area_${action}`,
      entityType: 'representative_area',
      entityId: areaId,
      oldValue: prev ? { nameAr: prev.nameAr, active: prev.active, primaryRepId: prev.primaryRepId || '', assignedRepIds: prev.assignedRepIds || [] } : null,
      newValue: r.data,
      reason: reason || `تحديث المنطقة ${areaId}`,
    });
  });

  return { ok: true, areaId };
});

exports.updateRepresentativeSettings = onCall(async r => {
  const reason = optText(r.data?.reason, 500);
  const nowMs = Date.now();
  let finalVersion = 1;

  await db.runTransaction(async tx => {
    const adminUser = await loadActor(r, tx);
    if (!isAdminUser(adminUser)) deny('صلاحية الإدارة مطلوبة');
    const ref = db.doc('representative_settings/config');
    const snap = await tx.get(ref);
    const prev = snap.exists ? snap.data() : { ...policy.DEFAULT_SETTINGS };

    const next = { ...prev };
    let tariffChanged = false;
    const prevRates = { ...policy.DEFAULT_COMMISSION_RATES, ...(prev.commissionRates || {}) };
    const prevEnabled = { ...policy.DEFAULT_ENABLED_TYPES, ...(prev.enabledTypes || {}) };
    const newRates = { ...prevRates };
    const newEnabled = { ...prevEnabled };

    if (r.data?.commissionRates && typeof r.data.commissionRates === 'object') {
      for (const type of policy.ACTIVITY_TYPES) {
        if (r.data.commissionRates[type] !== undefined) {
          const v = Number(r.data.commissionRates[type]);
          if (!Number.isSafeInteger(v) || v <= 0 || v > 10000000) fail(`قيمة عمولة غير صالحة لـ ${type}`);
          if (newRates[type] !== v) tariffChanged = true;
          newRates[type] = v;
        }
      }
    }
    if (r.data?.enabledTypes && typeof r.data.enabledTypes === 'object') {
      for (const type of policy.ACTIVITY_TYPES) {
        if (typeof r.data.enabledTypes[type] === 'boolean') {
          if (newEnabled[type] !== r.data.enabledTypes[type]) tariffChanged = true;
          newEnabled[type] = r.data.enabledTypes[type];
        }
      }
    }

    const effectiveFromMs = Number.isFinite(Number(r.data?.effectiveFromMs)) && Number(r.data.effectiveFromMs) > 0
      ? Number(r.data.effectiveFromMs)
      : nowMs;

    const prevVersion = Number.isInteger(prev.rateVersion) && prev.rateVersion > 0 ? prev.rateVersion : 1;
    const pendingVer = Number.isInteger(prev.pendingTariff?.rateVersion) ? prev.pendingTariff.rateVersion : 0;
    finalVersion = tariffChanged ? Math.max(prevVersion, pendingVer) + 1 : prevVersion;

    if (tariffChanged) {
      const tariffSnapshot = {
        rateVersion: finalVersion,
        commissionRates: newRates,
        enabledTypes: newEnabled,
        effectiveFromMs,
        updatedBy: adminUser.uid,
        updatedByName: actorDisplayName(adminUser),
        reason: reason || 'تحديث تعرفة العمولات',
        createdAtMs: nowMs,
      };

      if (effectiveFromMs > nowMs + 60000) {
        // Future scheduled tariff: keep current active rates until effectiveFromMs
        next.pendingTariff = tariffSnapshot;
      } else {
        next.commissionRates = newRates;
        next.enabledTypes = newEnabled;
        next.rateVersion = finalVersion;
        next.effectiveFromMs = effectiveFromMs;
        next.pendingTariff = null;
      }

      const prevHistory = Array.isArray(prev.tariffHistory) ? prev.tariffHistory.slice(-24) : [];
      next.tariffHistory = [tariffSnapshot, ...prevHistory];

      // Immutable versioned tariff document under representative_settings/
      tx.set(db.doc(`representative_settings/tariff_v${finalVersion}`), {
        ...tariffSnapshot,
        createdAt: FieldValue.serverTimestamp(),
      });
    } else {
      next.commissionRates = newRates;
      next.enabledTypes = newEnabled;
    }

    for (const key of ['defaultMonthlyTarget', 'unverifiedLeadProtectionHours', 'verifiedLeadProtectionDays', 'staleFollowUpDays', 'maxLeadsPerHour']) {
      if (r.data?.[key] !== undefined) {
        const v = Number(r.data[key]);
        if (!Number.isInteger(v) || v <= 0 || v > 1000) fail(`قيمة غير صالحة للحقل ${key}`);
        next[key] = v;
      }
    }
    next.updatedBy = adminUser.uid;
    next.updatedByName = actorDisplayName(adminUser);
    next.updatedAt = FieldValue.serverTimestamp();
    if (!snap.exists) next.createdAt = FieldValue.serverTimestamp();

    tx.set(ref, next, { merge: true });
    writeAudit(tx, {
      actorUid: adminUser.uid,
      actorName: actorDisplayName(adminUser),
      actorRole: 'admin',
      category: 'tariff',
      action: tariffChanged ? 'tariff_updated' : 'settings_updated',
      entityType: 'representative_settings',
      entityId: 'config',
      oldValue: {
        rateVersion: prevVersion,
        commissionRates: prevRates,
        enabledTypes: prevEnabled,
      },
      newValue: {
        rateVersion: finalVersion,
        commissionRates: newRates,
        enabledTypes: newEnabled,
        effectiveFromMs,
      },
      reason: reason || 'تحديث إعدادات وتعرفة العمولات',
    });
  });

  return { ok: true, rateVersion: finalVersion };
});

// ============================================================================
// 2. LEADS, VISITS & MULTI-FACTOR DUPLICATE DETECTION (ACTIVE REP)
// ============================================================================

async function requireActiveRep(r, tx) {
  const u = await loadActor(r, tx);
  const repRef = db.doc(`representatives/${u.uid}`);
  const repSnap = await (tx ? tx.get(repRef) : repRef.get());
  const rep = repSnap.exists ? repSnap.data() : null;
  if (!rep || rep.status !== 'active') {
    deny('هذا الإجراء متاح للمندوبين النشطين فقط');
  }
  return { u, rep, repRef };
}

exports.createRepresentativeLead = onCall(async r => {
  const { u, rep } = await requireActiveRep(r);
  const d = r.data || {};

  const activityName = reqText(d.activityName, 150, 'اسم النشاط مطلوب');
  const activityType = policy.normalizeActivityType(d.activityType);
  if (!activityType) fail('نوع النشاط غير صالح (مكتب عقاري، شاليه، مزرعة، قاعة مناسبات)');
  const ownerName = reqText(d.ownerName, 120, 'اسم المالك مطلوب');
  const normalizedPhone = policy.normalizeIraqiPhone(d.phone);
  if (!normalizedPhone) fail('رقم الهاتف العراقي غير صالح');
  const areaId = reqText(d.areaId, 64, 'المنطقة مطلوبة').toLowerCase();
  const address = reqText(d.address, 300, 'العنوان مطلوب');
  const locationDescription = optText(d.locationDescription, 300);
  const visitNotes = optText(d.visitNotes, 1000);
  const visitResult = optText(d.visitResult, 120) || 'interested';
  const ownerInterest = optText(d.ownerInterest, 60) || 'warm';
  const visitProofPhotos = Array.isArray(d.visitProofPhotos)
    ? d.visitProofPhotos.map(p => String(p).trim()).filter(p => p.startsWith(`representative_visit_proofs/${u.uid}/`)).slice(0, 5)
    : [];
  const location = d.location && Number.isFinite(Number(d.location.lat)) && Number.isFinite(Number(d.location.lng))
    ? { lat: Number(d.location.lat), lng: Number(d.location.lng) }
    : null;
  const clientDraftId = optText(d.clientDraftId, 128);
  const nowMs = Date.now();
  const visitDateMs = Number.isFinite(Number(d.visitDateMs)) ? Number(d.visitDateMs) : nowMs;
  const nextFollowUpAtMs = Number.isFinite(Number(d.nextFollowUpAtMs)) ? Number(d.nextFollowUpAtMs) : (nowMs + 2 * 86400000);

  // Offline idempotency: if this clientDraftId was already synced by this rep, return it safely
  if (clientDraftId) {
    const existingDraft = await db.collection('representative_leads')
      .where('representativeId', '==', u.uid)
      .where('clientDraftId', '==', clientDraftId)
      .limit(1)
      .get();
    if (!existingDraft.empty) {
      return { ok: true, leadId: existingDraft.docs[0].id, idempotentReplay: true };
    }
  }

  const settings = await loadSettings();

  // Rate limiting per representative (anti-spam / fraud)
  const oneHourAgo = nowMs - 3600000;
  const recentLeads = await db.collection('representative_leads')
    .where('representativeId', '==', u.uid)
    .where('createdAtMs', '>=', oneHourAgo)
    .get();
  if (recentLeads.size >= settings.maxLeadsPerHour) {
    throw new HttpsError('resource-exhausted', 'تم تجاوز الحد المسموح لتسجيل الفرص خلال الساعة؛ حاول لاحقاً');
  }

  // Multi-factor duplicate check across:
  // 1) Existing active/protected leads of same activityType
  // 2) Published offices (when activityType === 'office')
  // 3) Published/pending booking_venues (when activityType in chalet/farm/hall)
  const incomingCandidate = {
    activityName,
    activityType,
    phone: normalizedPhone,
    areaId,
    address,
    location,
  };

  const existingLeadsSnap = await db.collection('representative_leads')
    .where('activityType', '==', activityType)
    .limit(400)
    .get();

  let phoneRepeatCount = 0;
  for (const doc of existingLeadsSnap.docs) {
    const ex = doc.data();
    if (ex.phoneNormalized === normalizedPhone && ex.representativeId === u.uid) {
      phoneRepeatCount++;
    }
    if (!policy.isLeadProtectionActive(ex, settings, nowMs)) continue;
    const match = policy.evaluateDuplicateMatch(incomingCandidate, {
      activityName: ex.activityName,
      activityType: ex.activityType,
      phone: ex.phoneNormalized || ex.phone,
      areaId: ex.areaId,
      address: ex.address,
      location: ex.location,
      linkedOwnerUid: ex.linkedOwnerUid,
    });
    if (match.isDuplicate) {
      // Log duplicate detection internally WITHOUT leaking first rep's identity, phone, or notes!
      await writeAudit(null, {
        actorUid: u.uid,
        actorRole: 'representative',
        action: 'duplicate_lead_blocked',
        entityType: 'representative_lead',
        entityId: doc.id,
        newValue: { activityType, areaId, score: match.score, reasons: match.reasons },
        reason: 'منع تسجيل نشاط مكرر خلال فترة الحماية',
      });
      await enqueueNotification(null, {
        userId: u.uid,
        title: 'تنبيه تكرار محتمل',
        message: 'يوجد تسجيل مسبق لهذا النشاط في النظام؛ لا يمكن إعادة تسجيله خلال فترة الحماية.',
        type: 'representative_duplicate_detected',
      });
      // Generic non-leaking error message
      throw new HttpsError(
        'already-exists',
        'هذا النشاط مسجّل مسبقاً في النظام ولا يمكن تكراره خلال فترة الحماية الحالية.',
        { reason: 'duplicate_activity' },
      );
    }
  }

  // Also check already published activities in offices / booking_venues
  if (activityType === 'office') {
    const officesSnap = await db.collection('offices').where('status', '==', 'active').limit(300).get();
    for (const doc of officesSnap.docs) {
      const o = doc.data();
      const match = policy.evaluateDuplicateMatch(incomingCandidate, {
        activityName: o.name || o.officeName || '',
        activityType: 'office',
        phone: o.phone || o.phoneNumber || '',
        areaId: o.city || '',
        address: o.address || '',
        linkedOwnerUid: o.ownerId || '',
      });
      if (match.isDuplicate) {
        throw new HttpsError(
          'already-exists',
          'هذا المكتب العقاري منشور بالفعل داخل التطبيق ولا يمكن تسجيله كفرصة جديدة.',
          { reason: 'already_published_activity' },
        );
      }
    }
  } else {
    const venuesSnap = await db.collection('booking_venues').where('category', '==', activityType).limit(300).get();
    for (const doc of venuesSnap.docs) {
      const v = doc.data();
      if (v.deleted === true) continue;
      const match = policy.evaluateDuplicateMatch(incomingCandidate, {
        activityName: v.name || '',
        activityType: v.category,
        phone: v.ownerPhone || '',
        areaId: v.location || '',
        address: v.address || v.location || '',
        linkedOwnerUid: v.ownerId || '',
      });
      if (match.isDuplicate) {
        throw new HttpsError(
          'already-exists',
          'هذا النشاط مسجّل مسبقاً في التطبيق ولا يمكن تكراره كفرصة استقطاب جديدة.',
          { reason: 'already_published_activity' },
        );
      }
    }
  }

  // Fraud anomaly flags (non-blocking signal for admin review)
  const fraudFlags = [];
  if (phoneRepeatCount >= 4) fraudFlags.push('repeated_phone_same_rep');

  const leadRef = db.collection('representative_leads').doc();
  const visitRef = db.collection('representative_visits').doc();
  const protectionExpiresAt = policy.computeProtectionExpiryMs(false, settings, nowMs);

  await db.runTransaction(async tx => {
    const { repRef } = await requireActiveRep(r, tx);
    tx.create(leadRef, {
      leadId: leadRef.id,
      representativeId: u.uid,
      referralCode: rep.representativeCode,
      activityName,
      activityNameNormalized: policy.normalizeArabicText(activityName),
      activityType,
      ownerName,
      phone: d.phone.trim(),
      phoneNormalized: normalizedPhone,
      phoneVerificationStatus: 'unverified',
      areaId,
      address,
      locationDescription,
      location,
      visitNotes,
      visitDateMs,
      visitResult,
      ownerInterest,
      visitProofPhotos,
      leadStatus: 'new',
      attributionStatus: 'pending',
      linkedOwnerUid: null,
      linkedActivityId: null,
      protectionExpiresAt,
      fraudFlags,
      clientDraftId: clientDraftId || null,
      lastFollowUpAtMs: nowMs,
      nextFollowUpAtMs,
      createdAtMs: nowMs,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    tx.create(visitRef, {
      visitId: visitRef.id,
      leadId: leadRef.id,
      representativeId: u.uid,
      activityName,
      activityType,
      areaId,
      visitDateMs,
      result: visitResult,
      notes: visitNotes,
      proofPhotos: visitProofPhotos,
      followUpStatus: 'scheduled',
      nextFollowUpAtMs,
      clientDraftId: clientDraftId ? `init_${clientDraftId}` : null,
      createdAtMs: nowMs,
      createdAt: FieldValue.serverTimestamp(),
    });

    tx.update(repRef, {
      'stats.leadsCount': FieldValue.increment(1),
      'stats.visitsCount': FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp(),
    });

    writeAudit(tx, {
      actorUid: u.uid,
      actorRole: 'representative',
      action: 'lead_created',
      entityType: 'representative_lead',
      entityId: leadRef.id,
      newValue: { activityName, activityType, areaId, fraudFlags },
    });
  });

  return { ok: true, leadId: leadRef.id, visitId: visitRef.id, protectionExpiresAt };
});

exports.updateRepresentativeLead = onCall(async r => {
  const leadId = reqId(r.data?.leadId, 'معرف الفرصة مطلوب');
  const d = r.data || {};

  await db.runTransaction(async tx => {
    const { u } = await requireActiveRep(r, tx);
    const ref = db.doc(`representative_leads/${leadId}`);
    const snap = await tx.get(ref);
    if (!snap.exists) fail('الفرصة غير موجودة');
    const lead = snap.data();
    if (lead.representativeId !== u.uid) deny('لا يمكنك تعديل فرص مندوب آخر');
    if (['published', 'approved', 'under_admin_review'].includes(lead.leadStatus)) {
      fail('لا يمكن تعديل الفرصة بعد دخولها مرحلة المراجعة أو النشر');
    }

    const patch = { updatedAt: FieldValue.serverTimestamp(), lastFollowUpAtMs: Date.now() };
    if (typeof d.visitNotes === 'string') patch.visitNotes = d.visitNotes.trim().slice(0, 1000);
    if (typeof d.ownerInterest === 'string' && d.ownerInterest.trim()) {
      patch.ownerInterest = d.ownerInterest.trim().slice(0, 60);
    }
    if (Number.isFinite(Number(d.nextFollowUpAtMs))) {
      patch.nextFollowUpAtMs = Number(d.nextFollowUpAtMs);
    }
    if (d.leadStatus !== undefined) {
      const nextStatus = String(d.leadStatus).trim();
      if (!policy.REP_ALLOWED_LEAD_STATUSES.includes(nextStatus)) {
        deny('لا يملك المندوب صلاحية تعيين هذه الحالة');
      }
      patch.leadStatus = nextStatus;
    }

    tx.update(ref, patch);
    writeAudit(tx, {
      actorUid: u.uid,
      actorRole: 'representative',
      action: 'lead_updated',
      entityType: 'representative_lead',
      entityId: leadId,
      oldValue: { leadStatus: lead.leadStatus },
      newValue: patch,
    });
  });

  return { ok: true };
});

exports.addRepresentativeVisit = onCall(async r => {
  const { u } = await requireActiveRep(r);
  const d = r.data || {};
  const leadId = d.leadId ? reqId(d.leadId) : null;
  const result = reqText(d.result, 120, 'نتيجة الزيارة مطلوبة');
  const notes = optText(d.notes, 1000);
  const proofPhotos = Array.isArray(d.proofPhotos)
    ? d.proofPhotos.map(p => String(p).trim()).filter(p => p.startsWith(`representative_visit_proofs/${u.uid}/`)).slice(0, 5)
    : [];
  const clientDraftId = optText(d.clientDraftId, 128);
  const nowMs = Date.now();
  const visitDateMs = Number.isFinite(Number(d.visitDateMs)) ? Number(d.visitDateMs) : nowMs;
  const nextFollowUpAtMs = Number.isFinite(Number(d.nextFollowUpAtMs)) ? Number(d.nextFollowUpAtMs) : null;

  if (clientDraftId) {
    const existing = await db.collection('representative_visits')
      .where('representativeId', '==', u.uid)
      .where('clientDraftId', '==', clientDraftId)
      .limit(1)
      .get();
    if (!existing.empty) {
      return { ok: true, visitId: existing.docs[0].id, idempotentReplay: true };
    }
  }

  const visitRef = db.collection('representative_visits').doc();
  await db.runTransaction(async tx => {
    const { repRef } = await requireActiveRep(r, tx);
    let activityName = optText(d.activityName, 150) || 'زيارة ميدانية';
    let activityType = policy.normalizeActivityType(d.activityType) || 'office';
    let areaId = optText(d.areaId, 64).toLowerCase();

    if (leadId) {
      const leadRef = db.doc(`representative_leads/${leadId}`);
      const leadSnap = await tx.get(leadRef);
      if (!leadSnap.exists) fail('الفرصة المرتبطة غير موجودة');
      const lead = leadSnap.data();
      if (lead.representativeId !== u.uid) deny('لا يمكنك تسجيل زيارة لفرصة مندوب آخر');
      activityName = lead.activityName;
      activityType = lead.activityType;
      areaId = lead.areaId;
      tx.update(leadRef, {
        lastFollowUpAtMs: nowMs,
        ...(nextFollowUpAtMs ? { nextFollowUpAtMs } : {}),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    tx.create(visitRef, {
      visitId: visitRef.id,
      leadId,
      representativeId: u.uid,
      activityName,
      activityType,
      areaId,
      visitDateMs,
      result,
      notes,
      proofPhotos,
      followUpStatus: nextFollowUpAtMs ? 'scheduled' : 'completed',
      nextFollowUpAtMs,
      clientDraftId: clientDraftId || null,
      createdAtMs: nowMs,
      createdAt: FieldValue.serverTimestamp(),
    });

    tx.update(repRef, {
      'stats.visitsCount': FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });

  return { ok: true, visitId: visitRef.id };
});

// ============================================================================
// 3. REFERRALS (METHOD A) & ADMIN ATTRIBUTION VERIFICATION (METHOD B)
// ============================================================================

async function findRepByReferralCode(code) {
  let snap = await db.collection('representatives')
    .where('representativeCode', '==', code)
    .limit(1)
    .get();
  if (!snap.empty) return snap.docs[0];
  snap = await db.collection('representatives')
    .where('legacyCodes', 'array-contains', code)
    .limit(1)
    .get();
  return snap.empty ? null : snap.docs[0];
}

exports.resolveReferralCode = onCall(async r => {
  const code = policy.validateReferralCodeFormat(r.data?.referralCode);
  if (!code) return { valid: false };

  const repDoc = await findRepByReferralCode(code);
  if (!repDoc) return { valid: false };

  const rep = repDoc.data();
  if (rep.status !== 'active') return { valid: false, inactive: true };
  if (r.auth?.uid && r.auth.uid === rep.uid) {
    return { valid: false, selfReferral: true };
  }

  if (r.data?.trackClick === true) {
    await repDoc.ref.update({
      'stats.linkClicks': FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp(),
    });
  }

  return {
    valid: true,
    referralCode: rep.representativeCode,
    shortId: rep.shortId || rep.representativeCode,
    representativeName: rep.displayName || 'مندوب عقارات الانبار',
  };
});

exports.recordReferralAttribution = onCall(async r => {
  const owner = await loadActor(r);
  const d = r.data || {};
  const code = policy.validateReferralCodeFormat(d.referralCode);
  if (!code) fail('كود الإحالة غير صالح');

  const activityType = policy.normalizeActivityType(d.activityType);
  if (!activityType) fail('نوع النشاط غير صالح');
  const activityId = reqId(d.activityId, 'معرف النشاط أو الطلب مطلوب');
  const applicationId = d.applicationId ? reqId(d.applicationId) : activityId;
  const referralSource = ['deep_link', 'qr_code', 'manual_code'].includes(d.referralSource)
    ? d.referralSource
    : 'manual_code';

  const repDoc = await findRepByReferralCode(code);
  if (!repDoc) fail('كود الإحالة غير موجود');
  const rep = repDoc.data();
  if (rep.status !== 'active') fail('كود الإحالة غير نشط حالياً');

  // Anti-fraud: representative cannot refer themselves!
  if (rep.uid === owner.uid) {
    deny('لا يمكن للمندوب استخدام كود الإحالة الخاص به لنشاطه الشخصي');
  }

  // Verify the owner actually owns the referenced application/venue
  let actPhoneRaw = '';
  if (activityType === 'office') {
    const reqSnap = await db.doc(`officeRequests/${applicationId}`).get();
    if (!reqSnap.exists) fail('طلب المكتب العقاري غير موجود');
    const reqData = reqSnap.data();
    if (reqData.ownerId !== owner.uid && reqData.userId !== owner.uid) {
      deny('لا يمكنك ربط إحالة لطلب لا يخص حسابك');
    }
    actPhoneRaw = reqData.phone || reqData.ownerPhone || '';
  } else {
    const venueSnap = await db.doc(`booking_venues/${activityId}`).get();
    if (!venueSnap.exists) fail('النشاط غير موجود');
    const venueData = venueSnap.data();
    if (venueData.ownerId !== owner.uid) {
      deny('لا يمكنك ربط إحالة لنشاط لا تملكه');
    }
    actPhoneRaw = venueData.phone || venueData.ownerPhone || '';
  }

  // Optional match to an existing lead of this rep
  const ownerPhoneNorm = policy.normalizeIraqiPhone(owner.phone || owner.phoneNumber || '')
    || policy.normalizeIraqiPhone(actPhoneRaw);
  let matchedLeadId = null;
  if (ownerPhoneNorm) {
    const leadsSnap = await db.collection('representative_leads')
      .where('representativeId', '==', rep.uid)
      .where('activityType', '==', activityType)
      .where('phoneNormalized', '==', ownerPhoneNorm)
      .limit(5)
      .get();
    const openLead = leadsSnap.docs.find(s => !s.data().linkedActivityId);
    if (openLead) matchedLeadId = openLead.id;
  }

  const entityKey = `${activityType === 'office' ? 'office' : 'venue'}_${activityId}`;
  const attrRef = db.doc(`representative_attributions/${entityKey}`);
  const referralRef = db.doc(`representative_referrals/${entityKey}`);
  const nowMs = Date.now();

  await db.runTransaction(async tx => {
    const settings = await loadSettings(tx);
    const existingAttr = await tx.get(attrRef);
    if (existingAttr.exists) {
      // Idempotent if same rep; refuse silent hijack by another rep
      if (existingAttr.data().representativeId === rep.uid) return;
      fail('هذا النشاط مرتبط مسبقاً بإحالة أخرى؛ تواصل مع الإدارة لأي مراجعة');
    }

    const referralDoc = {
      referralId: referralRef.id,
      representativeId: rep.uid,
      referralCode: code,
      referralSource,
      ownerUid: owner.uid,
      applicationId,
      activityId,
      activityType,
      attributionStatus: 'owner_confirmed',
      confirmedAt: FieldValue.serverTimestamp(),
      verifiedBy: null,
      verifiedAt: null,
      createdAt: FieldValue.serverTimestamp(),
      createdAtMs: nowMs,
    };

    const attrDoc = {
      attributionId: attrRef.id,
      entityKey,
      representativeId: rep.uid,
      referralCode: code,
      referralSource,
      ownerUid: owner.uid,
      applicationId,
      activityId,
      activityType,
      leadId: matchedLeadId,
      attributionStatus: 'owner_confirmed',
      ownerConfirmedAt: FieldValue.serverTimestamp(),
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };

    tx.create(referralRef, referralDoc);
    tx.create(attrRef, attrDoc);
    tx.update(repDoc.ref, {
      'stats.referralSignups': FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp(),
    });

    if (matchedLeadId) {
      tx.update(db.doc(`representative_leads/${matchedLeadId}`), {
        linkedOwnerUid: owner.uid,
        linkedActivityId: activityId,
        attributionStatus: 'owner_confirmed',
        phoneVerificationStatus: 'verified',
        leadStatus: 'under_admin_review',
        protectionExpiresAt: policy.computeProtectionExpiryMs(true, settings, nowMs),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    writeAudit(tx, {
      actorUid: owner.uid,
      actorRole: 'owner',
      action: 'referral_owner_confirmed',
      entityType: 'representative_attribution',
      entityId: attrRef.id,
      newValue: { representativeId: rep.uid, referralCode: code, activityType, activityId },
    });

    enqueueNotification(tx, {
      userId: rep.uid,
      title: 'تأكيد إحالة من صاحب نشاط',
      message: 'قام صاحب النشاط بتأكيد الإحالة وتقديم طلبه للمراجعة الإدارية.',
      type: 'representative_referral_confirmed',
      extra: { activityId, activityType },
    });
  });

  return { ok: true, attributionId: attrRef.id, representativeId: rep.uid };
});

// Method B: Admin manual attribution verification / approval / rejection / reassignment
exports.adminVerifyAttribution = onCall(async r => {
  const d = r.data || {};
  const activityType = policy.normalizeActivityType(d.activityType);
  if (!activityType) fail('نوع النشاط غير صالح');
  const activityId = reqId(d.activityId, 'معرف النشاط مطلوب');
  const decision = reqText(d.decision, 32);
  if (!['approve', 'reject', 'reassign', 'needs_info', 'dispute'].includes(decision)) fail('قرار التحقق غير صالح');
  const reason = reqText(d.reason, 500, 'سبب القرار الإداري مطلوب');
  const evidenceSummary = optText(d.evidenceSummary, 600);
  const adminNotes = optText(d.adminNotes, 600);
  const newRepId = (decision === 'approve' || decision === 'reassign')
    ? reqId(d.representativeId, 'معرف المندوب مطلوب')
    : null;
  const leadId = d.leadId ? reqId(d.leadId) : null;

  const entityKey = `${activityType === 'office' ? 'office' : 'venue'}_${activityId}`;
  const attrRef = db.doc(`representative_attributions/${entityKey}`);
  const refRef = db.doc(`representative_referrals/${entityKey}`);

  let shouldTryCommission = false;
  let deniedOutcome = null;

  await db.runTransaction(async tx => {
    const adminUser = await loadActor(r, tx);
    if (!isAdminUser(adminUser)) {
      deniedOutcome = {
        kind: 'deny',
        actorUid: adminUser.uid,
        actorName: actorDisplayName(adminUser),
        actorRole: 'user',
        action: 'attribution_verify_unauthorized_denied',
        entityType: 'representative_attribution',
        entityId: attrRef.id,
        reason: 'محاولة التحقق من الإسناد دون صلاحية إدارة',
        message: 'صلاحية الإدارة مطلوبة للتحقق من الإسناد',
      };
      return;
    }

    const attrSnap = await tx.get(attrRef);
    const prevAttr = attrSnap.exists ? attrSnap.data() : null;

    // H-4: Admin cannot verify/reassign an attribution belonging to themselves or assign to themselves
    if ((newRepId && newRepId === adminUser.uid) || prevAttr?.representativeId === adminUser.uid) {
      deniedOutcome = {
        kind: 'deny',
        actorUid: adminUser.uid,
        actorName: actorDisplayName(adminUser),
        action: 'attribution_self_action_denied',
        entityType: 'representative_attribution',
        entityId: attrRef.id,
        newValue: { decision, newRepId },
        reason: 'محاولة المدير اعتماد أو تعديل إسناد يخصه شخصياً',
        message: 'لا يمكن للمدير اعتماد أو تعديل إسناد يكون طرفاً فيه',
      };
      return;
    }

    // Fetch target activity owner to enforce anti-self-referral & check publish state
    const activityDocSnap = activityType === 'office'
      ? await tx.get(db.doc(`offices/${activityId}`))
      : await tx.get(db.doc(`booking_venues/${activityId}`));
    const reqDocSnap = activityType === 'office' && !activityDocSnap.exists
      ? await tx.get(db.doc(`officeRequests/${activityId}`))
      : null;
    const actData = activityDocSnap.exists ? activityDocSnap.data() : (reqDocSnap?.exists ? reqDocSnap.data() : null);
    if (!actData) fail('النشاط غير موجود');
    const ownerUid = actData.ownerId || actData.userId;

    let repData = null;
    if (newRepId) {
      const repSnap = await tx.get(db.doc(`representatives/${newRepId}`));
      if (!repSnap.exists) fail('ملف المندوب غير موجود');
      repData = repSnap.data();
      if (newRepId === ownerUid) fail('لا يمكن إسناد النشاط لصاحبه كمندوب');
    }

    const isPublished = activityType === 'office'
      ? (activityDocSnap.exists && actData.status === 'active')
      : (activityDocSnap.exists && actData.active === true && actData.verificationStatus === 'verified' && actData.deleted !== true);

    const targetLeadId = leadId || prevAttr?.leadId || null;
    const leadRef = targetLeadId ? db.doc(`representative_leads/${targetLeadId}`) : null;
    const linkedLeadQuery = (!targetLeadId && newRepId)
      ? db.collection('representative_leads')
          .where('representativeId', '==', newRepId)
          .where('linkedActivityId', '==', activityId)
          .limit(1)
      : null;
    const visitsQuery = newRepId
      ? db.collection('representative_visits').where('representativeId', '==', newRepId)
      : null;

    // Firestore requires all transaction reads BEFORE any writes
    const commRef = db.doc(`representative_commissions/${entityKey}`);
    const [commSnap, leadSnap, linkedLeadSnap, visitsSnap] = await Promise.all([
      tx.get(commRef),
      leadRef ? tx.get(leadRef) : Promise.resolve(null),
      linkedLeadQuery ? tx.get(linkedLeadQuery) : Promise.resolve(null),
      visitsQuery ? tx.get(visitsQuery) : Promise.resolve(null),
    ]);

    if (decision === 'approve' || decision === 'reassign') {
      if (!evidenceSummary || evidenceSummary.trim().length < 10) {
        deniedOutcome = {
          kind: 'fail',
          actorUid: adminUser.uid,
          actorName: actorDisplayName(adminUser),
          action: 'attribution_missing_evidence_summary_denied',
          entityType: 'representative_attribution',
          entityId: attrRef.id,
          newValue: { decision, newRepId },
          reason: 'رفض اعتماد إسناد يدوي لغياب ملخص الدليل (evidenceSummary)',
          message: 'ملخص دليل الاستقطاب (10 أحرف على الأقل) إلزامي عند الاعتماد الإداري',
        };
        return;
      }

      const toVisitMs = (val) => {
        if (!val) return 0;
        if (typeof val.toMillis === 'function') return val.toMillis();
        if (typeof val === 'number' && Number.isFinite(val)) return val;
        return 0;
      };
      const repVisits = visitsSnap
        ? visitsSnap.docs
            .map(d => ({ ...(d.data() || {}), visitId: d.id }))
            .sort((a, b) => {
              const bMs = Math.max(toVisitMs(b.visitDateMs ?? b.visitDate), toVisitMs(b.createdAtMs ?? b.createdAt));
              const aMs = Math.max(toVisitMs(a.visitDateMs ?? a.visitDate), toVisitMs(a.createdAtMs ?? a.createdAt));
              return bMs - aMs;
            })
        : [];
      let hasVerifiedAcquisitionProof = false;

      if (targetLeadId) {
        if (!leadSnap || !leadSnap.exists) {
          deniedOutcome = {
            kind: 'fail',
            actorUid: adminUser.uid,
            actorName: actorDisplayName(adminUser),
            action: 'attribution_invalid_lead_denied',
            entityType: 'representative_attribution',
            entityId: attrRef.id,
            newValue: { decision, newRepId, leadId: targetLeadId },
            reason: 'رفض اعتماد إسناد لعدم وجود سجل leadId',
            message: 'سجل الاستقطاب (leadId) غير موجود ولا يمكن اعتماد الإسناد بدونه',
          };
          return;
        }
        const leadData = leadSnap.data() || {};
        if (['rejected', 'expired'].includes(String(leadData.leadStatus || ''))) {
          deniedOutcome = {
            kind: 'fail',
            actorUid: adminUser.uid,
            actorName: actorDisplayName(adminUser),
            action: 'attribution_lead_status_invalid_denied',
            entityType: 'representative_attribution',
            entityId: attrRef.id,
            newValue: { decision, newRepId, leadId: targetLeadId, leadStatus: leadData.leadStatus },
            reason: `رفض اعتماد إسناد لحالة سجل غير مؤهلة (${leadData.leadStatus})`,
            message: 'سجل الاستقطاب مرفوض أو منتهي الصلاحية ولا يصلح دليلاً للاعتماد',
          };
          return;
        }
        if (leadData.representativeId !== newRepId && decision === 'approve') {
          deniedOutcome = {
            kind: 'fail',
            actorUid: adminUser.uid,
            actorName: actorDisplayName(adminUser),
            action: 'attribution_lead_owner_mismatch_denied',
            entityType: 'representative_attribution',
            entityId: attrRef.id,
            newValue: { decision, newRepId, leadId: targetLeadId, leadRep: leadData.representativeId },
            reason: 'رفض اعتماد إسناد لأن سجل الاستقطاب لا يخص المندوب المستهدف',
            message: 'سجل الاستقطاب (leadId) لا يخص هذا المندوب',
          };
          return;
        }
        const hasLeadVisit =
          Number(leadData.visitsCount || 0) >= 1 ||
          (typeof leadData.lastVisitResult === 'string' && leadData.lastVisitResult.trim().length > 0) ||
          (Array.isArray(leadData.visitProofPhotos) && leadData.visitProofPhotos.length > 0) ||
          Boolean(leadData.nextFollowUpAtMs) ||
          repVisits.some(v => v.leadId === targetLeadId && typeof v.result === 'string' && v.result.trim().length > 0);
        if (!hasLeadVisit) {
          deniedOutcome = {
            kind: 'fail',
            actorUid: adminUser.uid,
            actorName: actorDisplayName(adminUser),
            action: 'attribution_no_visit_followup_denied',
            entityType: 'representative_attribution',
            entityId: attrRef.id,
            newValue: { decision, newRepId, leadId: targetLeadId },
            reason: 'رفض اعتماد إسناد لغياب زيارة أو متابعة ميدانية موثقة',
            message: 'لا توجد زيارة ميدانية أو متابعة موثقة في سجل الاستقطاب لإثبات استحقاق العمولة',
          };
          return;
        }
        hasVerifiedAcquisitionProof = true;
      } else {
        const hasActivityVisit = repVisits.some(
          v =>
            (v.activityId === activityId || v.linkedActivityId === activityId) &&
            typeof v.result === 'string' &&
            v.result.trim().length > 0,
        );
        const linkedLeadDoc = linkedLeadSnap && !linkedLeadSnap.empty ? linkedLeadSnap.docs[0] : null;
        const linkedLeadData = linkedLeadDoc ? (linkedLeadDoc.data() || {}) : null;
        const hasLinkedLeadProof =
          linkedLeadData &&
          !['rejected', 'expired'].includes(String(linkedLeadData.leadStatus || '')) &&
          (Number(linkedLeadData.visitsCount || 0) >= 1 ||
            (typeof linkedLeadData.lastVisitResult === 'string' && linkedLeadData.lastVisitResult.trim().length > 0) ||
            (Array.isArray(linkedLeadData.visitProofPhotos) && linkedLeadData.visitProofPhotos.length > 0) ||
            Boolean(linkedLeadData.nextFollowUpAtMs) ||
            repVisits.some(v => v.leadId === linkedLeadDoc.id && typeof v.result === 'string' && v.result.trim().length > 0));
        const isConfirmedForRep =
          prevAttr?.attributionStatus === 'owner_confirmed' &&
          prevAttr?.representativeId === newRepId;
        if (hasActivityVisit || hasLinkedLeadProof || (decision === 'approve' && isConfirmedForRep)) {
          hasVerifiedAcquisitionProof = true;
        }
      }

      if (!hasVerifiedAcquisitionProof) {
        deniedOutcome = {
          kind: 'fail',
          actorUid: adminUser.uid,
          actorName: actorDisplayName(adminUser),
          action: 'attribution_missing_acquisition_proof_denied',
          entityType: 'representative_attribution',
          entityId: attrRef.id,
          newValue: { decision, newRepId },
          reason: 'رفض اعتماد إسناد لعدم وجود leadId مؤكد أو سجل زيارة للمندوب',
          message: 'يتعذر الاعتماد دون دليل استقطاب موثق (leadId مع زيارة/متابعة أو سجل زيارة أو تأكيد مالك معتمد)',
        };
        return;
      }
    }

    if (decision === 'reject' || decision === 'needs_info' || decision === 'dispute') {
      if (decision === 'reject' && commSnap.exists && commSnap.data().status === 'Paid') {
        fail('لا يمكن رفض إسناد عمولة تم صرفها مسبقاً');
      }
      const nextStatus = decision === 'reject'
        ? 'rejected'
        : (decision === 'needs_info' ? 'needs_info' : 'disputed');
      tx.set(attrRef, {
        attributionId: attrRef.id,
        entityKey,
        activityId,
        activityType,
        ownerUid,
        representativeId: prevAttr?.representativeId || null,
        attributionStatus: nextStatus,
        verifiedBy: adminUser.uid,
        verifiedByName: actorDisplayName(adminUser),
        verifiedAt: FieldValue.serverTimestamp(),
        verificationReason: reason,
        adminReason: reason,
        evidenceSummary: evidenceSummary || prevAttr?.evidenceSummary || '',
        adminNotes: adminNotes || prevAttr?.adminNotes || '',
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });

      if (decision === 'dispute' && commSnap.exists && ['Eligible', 'UnderReview'].includes(commSnap.data().status)) {
        tx.update(commRef, {
          disputeHeld: true,
          status: 'UnderReview',
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
      if (decision === 'reject' && commSnap.exists && !['Rejected', 'Paid'].includes(commSnap.data().status)) {
        tx.update(commRef, {
          status: 'Rejected',
          disputeHeld: false,
          rejectedBy: adminUser.uid,
          rejectedReason: reason,
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
    } else {
      if (decision === 'reassign' && commSnap.exists && commSnap.data().status === 'Paid') {
        fail('لا يمكن إعادة إسناد عمولة تم صرفها مسبقاً');
      }
      const nextStatus = decision === 'reassign' ? 'reassigned' : 'admin_verified';
      tx.set(attrRef, {
        attributionId: attrRef.id,
        entityKey,
        representativeId: newRepId,
        previousRepresentativeId: decision === 'reassign' ? (prevAttr?.representativeId || null) : (prevAttr?.previousRepresentativeId || null),
        referralCode: repData.representativeCode,
        referralSource: prevAttr?.referralSource || 'admin_verified_visit',
        ownerUid,
        activityId,
        activityType,
        leadId: leadId || prevAttr?.leadId || null,
        attributionStatus: nextStatus,
        verifiedBy: adminUser.uid,
        verifiedByName: actorDisplayName(adminUser),
        verifiedAt: FieldValue.serverTimestamp(),
        verificationReason: reason,
        adminReason: reason,
        evidenceSummary: evidenceSummary || prevAttr?.evidenceSummary || '',
        adminNotes: adminNotes || prevAttr?.adminNotes || '',
        createdAt: prevAttr?.createdAt || FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });

      tx.set(refRef, {
        referralId: refRef.id,
        representativeId: newRepId,
        referralCode: repData.representativeCode,
        referralSource: prevAttr?.referralSource || 'admin_verified_visit',
        ownerUid,
        applicationId: activityId,
        activityId,
        activityType,
        attributionStatus: nextStatus,
        verifiedBy: adminUser.uid,
        verifiedAt: FieldValue.serverTimestamp(),
        createdAt: prevAttr?.createdAt || FieldValue.serverTimestamp(),
      }, { merge: true });

      if (commSnap.exists && decision === 'reassign') {
        tx.update(commRef, {
          representativeId: newRepId,
          status: commSnap.data().status === 'Approved' ? 'Approved' : 'Eligible',
          disputeHeld: false,
          verifiedBy: adminUser.uid,
          updatedAt: FieldValue.serverTimestamp(),
        });
      }

      if (leadId || prevAttr?.leadId) {
        const targetLeadId = leadId || prevAttr.leadId;
        tx.set(db.doc(`representative_leads/${targetLeadId}`), {
          linkedOwnerUid: ownerUid,
          linkedActivityId: activityId,
          attributionStatus: nextStatus,
          leadStatus: isPublished ? 'published' : 'under_admin_review',
          updatedAt: FieldValue.serverTimestamp(),
        }, { merge: true });
      }
      shouldTryCommission = isPublished && !commSnap.exists;
    }

    writeAudit(tx, {
      actorUid: adminUser.uid,
      actorRole: 'admin',
      action: `attribution_${decision}`,
      entityType: 'representative_attribution',
      entityId: attrRef.id,
      oldValue: prevAttr ? { representativeId: prevAttr.representativeId, attributionStatus: prevAttr.attributionStatus } : null,
      newValue: { representativeId: newRepId, decision },
      reason,
    });

    if (newRepId) {
      enqueueNotification(tx, {
        userId: newRepId,
        title: decision === 'reassign' ? 'إعادة إسناد نشاط' : 'اعتماد إسناد نشاط',
        message: decision === 'reassign'
          ? `تم إسناد النشاط (${actData.name || activityId}) إليك بقرار إداري.`
          : `تمت الموافقة الإدارية على إسناد النشاط (${actData.name || activityId}) إليك.`,
        type: `representative_attribution_${decision}`,
        extra: { activityId, activityType },
      });
    }
  });

  if (deniedOutcome) {
    await persistDeniedAudit(deniedOutcome);
    if (deniedOutcome.kind === 'deny') deny(deniedOutcome.message);
    fail(deniedOutcome.message);
  }

  // If the activity is ALREADY published and admin just verified attribution (Method B),
  // trigger idempotent commission issuance now!
  let commissionResult = null;
  if (shouldTryCommission) {
    commissionResult = await issueCommissionForPublishedActivity({ activityType, activityId });
  }

  return { ok: true, attributionId: attrRef.id, commissionResult };
});

// ============================================================================
// 4. DISPUTE MANAGEMENT (SECTION 19)
// ============================================================================

exports.openRepresentativeDispute = onCall(async r => {
  const u = await loadActor(r);
  const d = r.data || {};
  const activityType = policy.normalizeActivityType(d.activityType);
  if (!activityType) fail('نوع النشاط غير صالح');
  const activityId = reqId(d.activityId, 'معرف النشاط مطلوب');
  const reason = reqText(d.reason, 1000, 'سبب الاعتراض مطلوب');
  const disputeType = reqText(d.disputeType || 'attribution_claim', 64);
  const attachments = Array.isArray(d.attachments) ? d.attachments.map(x => String(x).trim()).filter(Boolean).slice(0, 5) : [];

  const entityKey = `${activityType === 'office' ? 'office' : 'venue'}_${activityId}`;
  const disputeRef = db.collection('representative_disputes').doc();

  await db.runTransaction(async tx => {
    const actorUser = await loadActor(r, tx);
    const attrRef = db.doc(`representative_attributions/${entityKey}`);
    const commRef = db.doc(`representative_commissions/${entityKey}`);
    const repRef = db.doc(`representatives/${actorUser.uid}`);
    const actReads = activityType === 'office'
      ? [tx.get(db.doc(`offices/${activityId}`)), tx.get(db.doc(`officeRequests/${activityId}`))]
      : [tx.get(db.doc(`booking_venues/${activityId}`))];
    const [attrSnap, commSnap, repSnap, ...actSnaps] = await Promise.all([
      tx.get(attrRef),
      tx.get(commRef),
      tx.get(repRef),
      ...actReads,
    ]);
    const attr = attrSnap.exists ? attrSnap.data() : null;
    const comm = commSnap.exists ? commSnap.data() : null;

    const isAdmin = isAdminUser(actorUser);
    const isActiveRep = actorUser.isRepresentative === true &&
      repSnap.exists &&
      repSnap.data().status === 'active';
    const isAttributedRep = attr?.representativeId === actorUser.uid;
    const isOwner = actSnaps.some(s => {
      if (!s.exists) return false;
      const ad = s.data() || {};
      return ad.ownerId === actorUser.uid || ad.userId === actorUser.uid;
    }) || (attr?.ownerUid === actorUser.uid);

    if (!isAdmin && !isActiveRep && !isAttributedRep && !isOwner) {
      deny('غير مصرح لك بفتح نزاع على هذا النشاط');
    }

    const actorRole = isAdmin
      ? 'admin'
      : ((isActiveRep || isAttributedRep) && !isOwner ? 'representative' : 'owner');

    tx.create(disputeRef, {
      disputeId: disputeRef.id,
      entityKey,
      activityType,
      activityId,
      disputeType,
      filedByUid: actorUser.uid,
      filedByRole: actorRole,
      currentRepresentativeId: attr?.representativeId || null,
      ownerUid: attr?.ownerUid || null,
      reason,
      attachments,
      status: 'open',
      resolution: null,
      resolvedBy: null,
      resolvedAt: null,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    // Freeze non-paid commission immediately until dispute is resolved
    if (comm && !['Paid', 'Rejected'].includes(comm.status)) {
      tx.update(commRef, {
        disputeHeld: true,
        openDisputeId: disputeRef.id,
        status: 'UnderReview',
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    if (attr) {
      tx.update(attrRef, {
        attributionStatus: 'disputed',
        openDisputeId: disputeRef.id,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    writeAudit(tx, {
      actorUid: actorUser.uid,
      actorRole,
      action: 'dispute_opened',
      entityType: 'representative_dispute',
      entityId: disputeRef.id,
      newValue: { entityKey, disputeType },
      reason,
    });

    if (attr?.representativeId && attr.representativeId !== actorUser.uid) {
      enqueueNotification(tx, {
        userId: attr.representativeId,
        title: 'فتح مراجعة / اعتراض على نشاط',
        message: 'تم فتح مراجعة إدارية بخصوص إسناد أحد الأنشطة وتم تعليق اعتماد العمولة لحين البت في المراجعة.',
        type: 'representative_dispute_opened',
        extra: { disputeId: disputeRef.id, activityId },
      });
    }
  });

  return { ok: true, disputeId: disputeRef.id };
});

exports.resolveRepresentativeDispute = onCall(async r => {
  const d = r.data || {};
  const disputeId = reqId(d.disputeId, 'معرف النزاع مطلوب');
  const decision = reqText(d.decision, 32);
  if (!['resolved_original', 'resolved_reassigned', 'rejected'].includes(decision)) {
    fail('قرار حل النزاع غير صالح');
  }
  const reason = reqText(d.reason, 1000, 'سبب القرار مطلوب');
  const targetRepId = decision === 'resolved_reassigned'
    ? reqId(d.newRepresentativeId, 'معرف المندوب الجديد مطلوب')
    : null;

  let deniedOutcome = null;

  await db.runTransaction(async tx => {
    const adminUser = await loadActor(r, tx);
    if (!isAdminUser(adminUser)) {
      deniedOutcome = {
        actorUid: adminUser.uid,
        actorName: actorDisplayName(adminUser),
        actorRole: 'user',
        action: 'dispute_resolve_unauthorized_denied',
        entityType: 'representative_dispute',
        entityId: disputeId,
        reason: 'محاولة حل نزاع دون صلاحية إدارة',
        message: 'صلاحية الإدارة مطلوبة لحل النزاعات',
      };
      return;
    }

    const disputeRef = db.doc(`representative_disputes/${disputeId}`);
    const disputeSnap = await tx.get(disputeRef);
    if (!disputeSnap.exists) fail('النزاع غير موجود');
    const disp = disputeSnap.data();
    if (!['open', 'under_review'].includes(disp.status)) fail('تم البت في هذا النزاع مسبقاً');

    const attrRef = db.doc(`representative_attributions/${disp.entityKey}`);
    const commRef = db.doc(`representative_commissions/${disp.entityKey}`);
    const [attrSnap, commSnap] = await Promise.all([tx.get(attrRef), tx.get(commRef)]);
    const attr = attrSnap.exists ? attrSnap.data() : null;
    const comm = commSnap.exists ? commSnap.data() : null;

    if (
      disp.filedByUid === adminUser.uid ||
      disp.currentRepresentativeId === adminUser.uid ||
      attr?.representativeId === adminUser.uid ||
      attr?.ownerUid === adminUser.uid ||
      (targetRepId && targetRepId === adminUser.uid)
    ) {
      deniedOutcome = {
        actorUid: adminUser.uid,
        actorName: actorDisplayName(adminUser),
        action: 'dispute_self_resolve_denied',
        entityType: 'representative_dispute',
        entityId: disputeId,
        newValue: { decision, targetRepId },
        reason: 'محاولة المدير البت في نزاع يكون طرفاً فيه أو يخصه',
        message: 'لا يمكن للمدير البت في نزاع يكون طرفاً فيه أو يخص حسابه',
      };
      return;
    }

    if (targetRepId) {
      const repSnap = await tx.get(db.doc(`representatives/${targetRepId}`));
      if (!repSnap.exists) fail('المندوب الجديد غير موجود');
      if (attr?.ownerUid && targetRepId === attr.ownerUid) fail('لا يمكن إسناد النشاط لصاحبه كمندوب');
    }

    tx.update(disputeRef, {
      status: decision,
      resolution: reason,
      resolvedRepresentativeId: targetRepId || attr?.representativeId || null,
      resolvedBy: adminUser.uid,
      resolvedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    if (attr) {
      const attrPatch = {
        openDisputeId: null,
        verificationReason: reason,
        adminReason: reason,
        updatedAt: FieldValue.serverTimestamp(),
      };
      if (decision === 'resolved_reassigned' && targetRepId) {
        attrPatch.previousRepresentativeId = attr.representativeId || null;
        attrPatch.representativeId = targetRepId;
        attrPatch.attributionStatus = 'reassigned';
      } else if (decision === 'resolved_original') {
        attrPatch.attributionStatus = 'admin_verified';
      } else if (decision === 'rejected') {
        attrPatch.attributionStatus = 'rejected';
      }
      tx.update(attrRef, attrPatch);
    }

    // Never create duplicate commission: update the single existing commission atomically
    if (comm && comm.status !== 'Paid') {
      const commPatch = {
        disputeHeld: false,
        openDisputeId: null,
        updatedAt: FieldValue.serverTimestamp(),
      };
      if (decision === 'resolved_reassigned' && targetRepId) {
        commPatch.previousRepresentativeId = comm.representativeId;
        commPatch.representativeId = targetRepId;
        commPatch.status = 'Eligible';
      } else if (decision === 'resolved_original') {
        commPatch.status = 'Eligible';
      } else if (decision === 'rejected') {
        commPatch.status = 'Rejected';
        commPatch.rejectionReason = reason;
      }
      tx.update(commRef, commPatch);
    }

    writeAudit(tx, {
      actorUid: adminUser.uid,
      actorRole: 'admin',
      action: `dispute_${decision}`,
      entityType: 'representative_dispute',
      entityId: disputeId,
      oldValue: { status: disp.status, representativeId: attr?.representativeId || null },
      newValue: { status: decision, representativeId: targetRepId || attr?.representativeId || null },
      reason,
    });

    const notifyUid = targetRepId || attr?.representativeId;
    if (notifyUid) {
      enqueueNotification(tx, {
        userId: notifyUid,
        title: 'قرار الإدارة في النزاع',
        message: `تم البت في المراجعة الإدارية للنشاط: ${reason}`,
        type: 'representative_dispute_resolved',
        extra: { disputeId, decision },
      });
    }
  });

  if (deniedOutcome) {
    await persistDeniedAudit(deniedOutcome);
    deny(deniedOutcome.message);
  }

  return { ok: true };
});

// ============================================================================
// 5. COMMISSION ENGINE — PUBLISHED-ONLY, ATOMIC, IDEMPOTENT (SECTION 5 & 12)
// ============================================================================

async function issueCommissionForPublishedActivity({ activityType, activityId }) {
  const normType = policy.normalizeActivityType(activityType);
  if (!normType) return { created: false, reason: 'invalid_activity_type' };

  const entityKey = `${normType === 'office' ? 'office' : 'venue'}_${activityId}`;
  const commRef = db.doc(`representative_commissions/${entityKey}`);
  const attrRef = db.doc(`representative_attributions/${entityKey}`);

  return db.runTransaction(async tx => {
    const [commSnap, attrSnap, settings] = await Promise.all([
      tx.get(commRef),
      tx.get(attrRef),
      loadSettings(tx),
    ]);

    // Strict idempotency: ONE commission per published activity, EVER!
    if (commSnap.exists) {
      return { created: false, reason: 'already_exists', commissionId: commRef.id };
    }
    if (!attrSnap.exists) {
      return { created: false, reason: 'no_attribution' };
    }

    const attr = attrSnap.data();
    if (!['owner_confirmed', 'admin_verified', 'reassigned'].includes(attr.attributionStatus)) {
      return { created: false, reason: `attribution_${attr.attributionStatus}` };
    }
    if (!attr.representativeId) {
      return { created: false, reason: 'missing_representative' };
    }

    // Verify actual published state on server right inside the transaction!
    const actSnap = normType === 'office'
      ? await tx.get(db.doc(`offices/${activityId}`))
      : await tx.get(db.doc(`booking_venues/${activityId}`));
    if (!actSnap.exists) {
      return { created: false, reason: 'activity_not_found' };
    }
    const act = actSnap.data();

    const isPublished = normType === 'office'
      ? act.status === 'active'
      : (act.active === true && act.verificationStatus === 'verified' && act.deleted !== true);

    if (!isPublished) {
      return { created: false, reason: 'not_published' };
    }

    // Verify ownership & anti-self-referral
    const ownerUid = act.ownerId || act.userId;
    if (!ownerUid || ownerUid === attr.representativeId) {
      return { created: false, reason: 'self_referral_blocked' };
    }

    const repRef = db.doc(`representatives/${attr.representativeId}`);
    const repSnap = await tx.get(repRef);
    if (!repSnap.exists) {
      return { created: false, reason: 'representative_not_found' };
    }

    const nowMs = Date.now();
    const tariff = policy.resolveCommissionAmount(normType, settings, nowMs);
    if (tariff.enabled === false) {
      return { created: false, reason: 'activity_type_commission_disabled' };
    }
    const monthKey = policy.monthKeyFromMs(nowMs);
    const targetRef = db.doc(`representative_targets/${attr.representativeId}_${monthKey}`);
    const targetSnap = await tx.get(targetRef);

    const commDoc = {
      commissionId: commRef.id,
      entityKey,
      representativeId: attr.representativeId,
      ownerUid,
      activityId,
      activityName: act.name || act.officeName || activityId,
      activityType: tariff.activityType,
      commissionAmount: tariff.commissionAmount,
      currency: tariff.currency,
      commissionRateVersion: tariff.commissionRateVersion,
      status: 'Eligible',
      disputeHeld: false,
      eligibleAt: FieldValue.serverTimestamp(),
      eligibleAtMs: nowMs,
      approvedAt: null,
      approvedBy: null,
      reviewedBy: null,
      paidAt: null,
      paidBy: null,
      payoutId: null,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };

    tx.create(commRef, commDoc);
    tx.update(repRef, {
      'stats.publishedCount': FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp(),
    });

    if (targetSnap.exists) {
      tx.update(targetRef, {
        publishedCount: FieldValue.increment(1),
        updatedAt: FieldValue.serverTimestamp(),
      });
    } else {
      tx.set(targetRef, {
        targetId: `${attr.representativeId}_${monthKey}`,
        representativeId: attr.representativeId,
        monthKey,
        monthlyTarget: repSnap.data().monthlyTarget || settings.defaultMonthlyTarget,
        publishedCount: 1,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    if (attr.leadId) {
      tx.set(db.doc(`representative_leads/${attr.leadId}`), {
        leadStatus: 'published',
        linkedActivityId: activityId,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }

    writeAudit(tx, {
      actorUid: 'system',
      actorRole: 'system',
      action: 'commission_issued_on_publish',
      entityType: 'representative_commission',
      entityId: commRef.id,
      newValue: {
        representativeId: attr.representativeId,
        activityType: tariff.activityType,
        commissionAmount: tariff.commissionAmount,
        commissionRateVersion: tariff.commissionRateVersion,
      },
    });

    enqueueNotification(tx, {
      userId: attr.representativeId,
      title: 'استحقاق عمولة جديدة',
      message: `تم نشر النشاط (${commDoc.activityName}) واستحققت عمولة بقيمة ${tariff.commissionAmount} ${tariff.currency}.`,
      type: 'representative_commission_eligible',
      deterministicId: `rep_comm_eligible_${commRef.id}`,
      extra: { commissionId: commRef.id, activityId, activityType: tariff.activityType },
    });

    return {
      created: true,
      commissionId: commRef.id,
      commissionAmount: tariff.commissionAmount,
      commissionRateVersion: tariff.commissionRateVersion,
    };
  });
}

// Trigger 1: Real Estate Office published (`offices/{officeId}` transitions to `status === 'active'`)
exports.onOfficePublishedCommission = onDocumentWritten(
  { document: 'offices/{officeId}', retry: true },
  async event => {
    const after = event.data?.after?.data();
    if (!after || after.status !== 'active') return;
    await issueCommissionForPublishedActivity({
      activityType: 'office',
      activityId: event.params.officeId,
    });
  },
);

// Trigger 2: Booking Venue (chalet / farm / hall) published (`active === true && verificationStatus === 'verified'`)
exports.onBookingVenuePublishedCommission = onDocumentWritten(
  { document: 'booking_venues/{venueId}', retry: true },
  async event => {
    const after = event.data?.after?.data();
    if (!after || after.active !== true || after.verificationStatus !== 'verified' || after.deleted === true) {
      return;
    }
    const type = policy.normalizeActivityType(after.category);
    if (!type || type === 'office') return;
    await issueCommissionForPublishedActivity({
      activityType: type,
      activityId: event.params.venueId,
    });
  },
);

// ============================================================================
// 6. COMMISSION REVIEW, APPROVAL & PAYOUT (ADMIN / FINANCE ADMIN ONLY)
// ============================================================================

exports.reviewRepresentativeCommission = onCall(async r => {
  const d = r.data || {};
  const commissionId = reqId(d.commissionId, 'معرف العمولة مطلوب');
  const nextStatus = reqText(d.status, 32);
  if (!['UnderReview', 'Approved', 'Rejected'].includes(nextStatus)) {
    fail('حالة المراجعة غير صالحة');
  }
  const reason = optText(d.reason, 500);
  if (nextStatus === 'Rejected' && !reason) fail('سبب رفض العمولة مطلوب');

  await db.runTransaction(async tx => {
    const actorUser = await loadActor(r, tx);
    if (!isFinanceAdminUser(actorUser)) deny('صلاحية الإدارة أو المالية مطلوبة لمراجعة العمولات');

    const ref = db.doc(`representative_commissions/${commissionId}`);
    const snap = await tx.get(ref);
    if (!snap.exists) fail('العمولة غير موجودة');
    const comm = snap.data();

    // Representative can NEVER review/approve their own commission even if admin
    if (comm.representativeId === actorUser.uid) {
      deny('لا يمكنك مراجعة أو اعتماد عمولتك الخاصة');
    }
    if (comm.disputeHeld === true && nextStatus === 'Approved') {
      fail('لا يمكن اعتماد العمولة لوجود نزاع مفتوح؛ يجب حسم النزاع أولاً');
    }
    if (!policy.canTransitionCommission(comm.status, nextStatus)) {
      fail(`لا يمكن نقل العمولة من (${comm.status}) إلى (${nextStatus})`);
    }

    const patch = {
      status: nextStatus,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (nextStatus === 'UnderReview') {
      patch.reviewedBy = actorUser.uid;
      patch.reviewedAt = FieldValue.serverTimestamp();
    } else if (nextStatus === 'Approved') {
      patch.approvedBy = actorUser.uid;
      patch.approvedAt = FieldValue.serverTimestamp();
      patch.approvedAtMs = Date.now();
    } else if (nextStatus === 'Rejected') {
      patch.rejectedBy = actorUser.uid;
      patch.rejectedAt = FieldValue.serverTimestamp();
      patch.rejectionReason = reason;
    }

    tx.update(ref, patch);

    writeAudit(tx, {
      actorUid: actorUser.uid,
      actorRole: isAdminUser(actorUser) ? 'admin' : 'finance_admin',
      action: `commission_${nextStatus.toLowerCase()}`,
      entityType: 'representative_commission',
      entityId: commissionId,
      oldValue: { status: comm.status },
      newValue: { status: nextStatus },
      reason,
    });

    if (nextStatus === 'Approved' || nextStatus === 'Rejected') {
      enqueueNotification(tx, {
        userId: comm.representativeId,
        title: nextStatus === 'Approved' ? 'تم اعتماد العمولة' : 'تم رفض العمولة',
        message: nextStatus === 'Approved'
          ? `تم اعتماد عمولتك بقيمة ${comm.commissionAmount} ${comm.currency} للنشاط (${comm.activityName}).`
          : `تم رفض العمولة للنشاط (${comm.activityName}): ${reason}`,
        type: `representative_commission_${nextStatus.toLowerCase()}`,
        extra: { commissionId },
      });
    }
  });

  return { ok: true };
});

exports.recordRepresentativePayout = onCall(async r => {
  const d = r.data || {};
  const repId = reqId(d.representativeId, 'معرف المندوب مطلوب');
  const commissionIds = Array.isArray(d.commissionIds)
    ? [...new Set(d.commissionIds.map(x => reqId(x)))]
    : [];
  if (!commissionIds.length || commissionIds.length > 100) {
    fail('اختر عمولة معتمدة واحدة على الأقل لتسجيل الصرف');
  }
  const paymentReference = reqText(d.paymentReference, 200, 'مرجع عملية الدفع مطلوب');
  const paymentMethod = optText(d.paymentMethod, 60) || 'manual_transfer';
  const receiptUrl = optText(d.receiptUrl, 512);
  const notes = optText(d.notes, 500);

  const payoutRef = db.collection('representative_payouts').doc();
  let totalAmount = 0;

  await db.runTransaction(async tx => {
    const actorUser = await loadActor(r, tx);
    if (!isFinanceAdminUser(actorUser)) deny('صلاحية المالية أو الإدارة مطلوبة لتسجيل الصرف');
    if (repId === actorUser.uid) deny('لا يمكنك تسجيل صرف مالي لحسابك الشخصي');

    const commRefs = commissionIds.map(id => db.doc(`representative_commissions/${id}`));
    const commSnaps = await Promise.all(commRefs.map(ref => tx.get(ref)));

    totalAmount = 0;
    let currency = 'IQD';
    for (let i = 0; i < commSnaps.length; i++) {
      const snap = commSnaps[i];
      if (!snap.exists) fail(`العمولة غير موجودة: ${commissionIds[i]}`);
      const c = snap.data();
      if (c.representativeId !== repId) fail('جميع العمولات يجب أن تخص نفس المندوب');
      if (c.status !== 'Approved') fail(`العمولة ${commissionIds[i]} ليست في حالة «معتمدة»`);
      if (c.disputeHeld === true) fail(`العمولة ${commissionIds[i]} معلّقة بسبب نزاع`);
      totalAmount += Number(c.commissionAmount);
      currency = c.currency || currency;
    }

    const nowMs = Date.now();
    tx.create(payoutRef, {
      payoutId: payoutRef.id,
      representativeId: repId,
      commissionIds,
      commissionsCount: commissionIds.length,
      totalAmount,
      currency,
      paymentMethod,
      paymentReference,
      receiptUrl: receiptUrl || null,
      notes,
      paidBy: actorUser.uid,
      paidAt: FieldValue.serverTimestamp(),
      paidAtMs: nowMs,
      createdAt: FieldValue.serverTimestamp(),
    });

    for (const ref of commRefs) {
      tx.update(ref, {
        status: 'Paid',
        payoutId: payoutRef.id,
        paymentReference,
        receiptUrl: receiptUrl || null,
        paidBy: actorUser.uid,
        paidAt: FieldValue.serverTimestamp(),
        paidAtMs: nowMs,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    writeAudit(tx, {
      actorUid: actorUser.uid,
      actorRole: isAdminUser(actorUser) ? 'admin' : 'finance_admin',
      action: 'payout_recorded',
      entityType: 'representative_payout',
      entityId: payoutRef.id,
      newValue: { representativeId: repId, commissionIds, totalAmount, paymentReference },
      reason: notes,
    });

    enqueueNotification(tx, {
      userId: repId,
      title: 'تم صرف عمولاتك',
      message: `تم تسجيل صرف مبلغ ${totalAmount} ${currency} (المرجع: ${paymentReference}).`,
      type: 'representative_payout_paid',
      extra: { payoutId: payoutRef.id, totalAmount },
    });
  });

  return { ok: true, payoutId: payoutRef.id, totalAmount };
});

// ============================================================================
// 7. SCHEDULED FOLLOW-UP REMINDERS & PROTECTION EXPIRY
// ============================================================================

exports.checkRepresentativeFollowUps = onSchedule('every 24 hours', async () => {
  const settings = await loadSettings();
  const nowMs = Date.now();
  const staleCutoffMs = nowMs - (Number(settings.staleFollowUpDays) || 7) * 86400000;

  const activeLeads = await db.collection('representative_leads')
    .where('leadStatus', 'in', ['new', 'awaiting_contact', 'awaiting_owner_confirmation', 'awaiting_data_completion'])
    .limit(300)
    .get();

  for (const doc of activeLeads.docs) {
    const lead = doc.data();
    const lastFollowUp = Number(lead.lastFollowUpAtMs || lead.createdAtMs || 0);
    if (lead.protectionExpiresAt && Number(lead.protectionExpiresAt) <= nowMs && lead.attributionStatus === 'pending') {
      await doc.ref.update({
        attributionStatus: 'expired',
        updatedAt: FieldValue.serverTimestamp(),
      });
      continue;
    }
    if (lastFollowUp > 0 && lastFollowUp <= staleCutoffMs) {
      const dayKey = new Date(nowMs).toISOString().slice(0, 10);
      await enqueueNotification(null, {
        userId: lead.representativeId,
        title: 'تذكير متابعة عميل محتمل',
        message: `مضى أكثر من ${settings.staleFollowUpDays} أيام دون متابعة للفرصة (${lead.activityName}).`,
        type: 'representative_stale_followup',
        deterministicId: `rep_stale_${doc.id}_${dayKey}`,
        extra: { leadId: doc.id },
      });
    }
  }
});

// Export internal helper for tests & admin reconciliation
exports._issueCommissionForPublishedActivity = issueCommissionForPublishedActivity;
