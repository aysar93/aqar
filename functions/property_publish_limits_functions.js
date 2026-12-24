'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const {
  getBaghdadDayKey,
  getNextBaghdadMidnightMs,
  normalizeLimitValue,
  isOfficeAccountExempt,
  resolveEffectivePublishPolicy,
  evaluatePublishAttempt,
} = require('./property_publish_limits_policy');

const GLOBAL_POLICY_DOC = 'settings/property_publish_limits';
const USER_LIMITS_COL = 'property_publish_user_limits';
const COUNTERS_COL = 'property_publish_counters';
const AUDIT_COL = 'property_publish_limit_audit_logs';

function dbInstance(override) {
  return override || getFirestore();
}

function requireAuth(req) {
  if (!req.auth || !req.auth.uid) {
    throw new HttpsError('unauthenticated', 'يرجى تسجيل الدخول أولاً.');
  }
  return req.auth.uid;
}

async function requireAdmin(db, uid) {
  const snap = await db.doc(`users/${uid}`).get();
  const data = snap.exists ? snap.data() : null;
  if (!data || data.isBlocked === true || data.isAdmin !== true) {
    throw new HttpsError('permission-denied', 'هذه العملية متاحة للإدارة فقط.');
  }
  return data;
}

async function resolveUserOfficeExemption(db, uid, userData, tx = null) {
  const accountMode = (userData?.accountMode || '').toString().trim();
  const activeOfficeId = (userData?.activeOfficeId || '').toString().trim();
  if (accountMode !== 'office' || !activeOfficeId) {
    return { isOfficeExempt: false, activeOfficeId: '', officeData: null };
  }
  const officeRef = db.doc(`offices/${activeOfficeId}`);
  const officeSnap = tx ? await tx.get(officeRef) : await officeRef.get();
  const officeData = officeSnap.exists ? officeSnap.data() : null;
  const exempt = isOfficeAccountExempt({
    userData: { ...userData, uid },
    officeData,
    activeOfficeId,
  });
  return { isOfficeExempt: exempt, activeOfficeId: exempt ? activeOfficeId : '', officeData: exempt ? officeData : null };
}

/**
 * Core: Returns the caller's (or specified user's if Admin) current publish quota.
 */
async function getPropertyPublishQuotaCore(req, deps = {}) {
  const db = dbInstance(deps.db);
  const nowMs = deps.nowMs ?? Date.now();
  const callerUid = requireAuth(req);
  const requestedUid = (req.data?.targetUid || callerUid).toString().trim();
  if (requestedUid !== callerUid) {
    await requireAdmin(db, callerUid);
  }

  const dayKey = getBaghdadDayKey(nowMs);
  const resetAtMs = getNextBaghdadMidnightMs(nowMs);
  const [userSnap, globalSnap, overrideSnap, counterSnap] = await Promise.all([
    db.doc(`users/${requestedUid}`).get(),
    db.doc(GLOBAL_POLICY_DOC).get(),
    db.doc(`${USER_LIMITS_COL}/${requestedUid}`).get(),
    db.doc(`${COUNTERS_COL}/${requestedUid}_${dayKey}`).get(),
  ]);
  const userData = userSnap.exists ? userSnap.data() : {};
  const { isOfficeExempt } = await resolveUserOfficeExemption(db, requestedUid, userData);
  const policy = resolveEffectivePublishPolicy({
    isOfficeExempt,
    globalPolicy: globalSnap.exists ? globalSnap.data() : null,
    userOverride: overrideSnap.exists ? overrideSnap.data() : null,
    nowMs,
  });
  const dailyUsedCount = counterSnap.exists ? Number(counterSnap.data()?.count || 0) : 0;

  let activePropertyCount = 0;
  if (policy.activeLimit !== null) {
    const activeSnap = await db
      .collection('properties')
      .where('publisherUid', '==', requestedUid)
      .where('status', 'in', ['pending', 'approved'])
      .get();
    activePropertyCount = activeSnap.size;
  }

  return {
    uid: requestedUid,
    dayKey,
    timeZone: 'Asia/Baghdad',
    resetAtMs,
    resetAtIso: new Date(resetAtMs).toISOString(),
    source: policy.source,
    isOfficeExempt: policy.isOfficeExempt,
    policyEnabled: policy.policyEnabled,
    dailyLimit: policy.dailyLimit,
    dailyUsedCount,
    dailyRemaining: policy.dailyLimit === null ? null : Math.max(0, policy.dailyLimit - dailyUsedCount),
    activeLimit: policy.activeLimit,
    activePropertyCount,
    activeRemaining: policy.activeLimit === null ? null : Math.max(0, policy.activeLimit - activePropertyCount),
  };
}

/**
 * Core: Atomically enforces daily/active publish limits in Asia/Baghdad inside a
 * Firestore Transaction, exempts verified/active offices strictly server-side,
 * prevents delete-and-republish bypass via monotonic daily counter, and enforces idempotency.
 */
async function publishPropertyWithLimitCore(req, deps = {}) {
  const db = dbInstance(deps.db);
  const nowMs = deps.nowMs ?? Date.now();
  const uid = requireAuth(req);
  const d = req.data || {};
  const propertyData = d.propertyData;
  if (!propertyData || typeof propertyData !== 'object') {
    throw new HttpsError('invalid-argument', 'بيانات العقار غير صالحة.');
  }
  const idempotencyKey = (d.idempotencyKey || '').toString().trim();
  if (!idempotencyKey || idempotencyKey.length > 120) {
    throw new HttpsError('invalid-argument', 'معرّف الطلب غير صالح.');
  }

  const dayKey = getBaghdadDayKey(nowMs);
  const userRef = db.doc(`users/${uid}`);
  const globalRef = db.doc(GLOBAL_POLICY_DOC);
  const overrideRef = db.doc(`${USER_LIMITS_COL}/${uid}`);
  const counterRef = db.doc(`${COUNTERS_COL}/${uid}_${dayKey}`);
  const idemRef = db.doc(`${COUNTERS_COL}/idem_${uid}_${idempotencyKey}`);
  const adCounterRef = db.doc('settings/properties');

  return db.runTransaction(async (tx) => {
    const [userSnap, globalSnap, overrideSnap, counterSnap, idemSnap, adCounterSnap] = await Promise.all([
      tx.get(userRef),
      tx.get(globalRef),
      tx.get(overrideRef),
      tx.get(counterRef),
      tx.get(idemRef),
      tx.get(adCounterRef),
    ]);
    if (!userSnap.exists) {
      throw new HttpsError('permission-denied', 'حساب المستخدم غير موجود.');
    }
    const userData = userSnap.data();
    if (userData.isBlocked === true) {
      throw new HttpsError('permission-denied', 'تم تقييد هذا الحساب.');
    }

    // Idempotent replay protection
    if (idemSnap.exists) {
      const existing = idemSnap.data();
      return {
        ok: true,
        idempotentReplay: true,
        propertyId: existing.propertyId,
        adNumber: existing.adNumber,
        status: existing.status,
      };
    }

    // Server-side office exemption check (NEVER trusts client propertyData.isOfficeProperty!)
    const { isOfficeExempt, activeOfficeId, officeData } = await resolveUserOfficeExemption(db, uid, userData, tx);
    const policy = resolveEffectivePublishPolicy({
      isOfficeExempt,
      globalPolicy: globalSnap.exists ? globalSnap.data() : null,
      userOverride: overrideSnap.exists ? overrideSnap.data() : null,
      nowMs,
    });

    const dailyUsedCount = counterSnap.exists ? Number(counterSnap.data()?.count || 0) : 0;
    let activePropertyCount = 0;
    if (!isOfficeExempt && policy.activeLimit !== null) {
      const activeSnap = await tx.get(
        db.collection('properties')
          .where('publisherUid', '==', uid)
          .where('status', 'in', ['pending', 'approved'])
      );
      activePropertyCount = activeSnap.size;
    }

    const decision = evaluatePublishAttempt({
      policy,
      dailyUsedCount,
      activePropertyCount,
      isEdit: false,
      isDuplicateIdempotency: false,
      nowMs,
    });
    if (!decision.allowed) {
      throw new HttpsError('resource-exhausted', decision.messageAr, {
        reason: decision.reason,
        dailyLimit: decision.dailyLimit ?? null,
        dailyUsedCount: decision.dailyUsedCount ?? dailyUsedCount,
        activeLimit: decision.activeLimit ?? null,
        activePropertyCount: decision.activePropertyCount ?? activePropertyCount,
        resetAtMs: decision.resetAtMs,
        resetAtIso: decision.resetAtIso,
        timeZone: 'Asia/Baghdad',
      });
    }

    const lastNumber = adCounterSnap.exists && typeof adCounterSnap.data()?.lastNumber === 'number'
      ? Math.trunc(adCounterSnap.data().lastNumber)
      : 0;
    const nextNumber = lastNumber + 1;
    const isVerifiedOffice = isOfficeExempt && officeData?.isVerified === true;
    const status = isVerifiedOffice ? 'approved' : 'pending';
    const propertyRef = db.collection('properties').doc();

    // Enforce server-owned identity & status fields (strip any client spoofing)
    const sanitized = {
      ...propertyData,
      adNumber: nextNumber,
      userId: uid,
      publisherUid: uid,
      officeId: isOfficeExempt ? activeOfficeId : '',
      officeName: isOfficeExempt ? (officeData?.name || '') : '',
      officeLogoUrl: isOfficeExempt ? (officeData?.logoUrl || '') : '',
      isOfficeProperty: isOfficeExempt,
      publisherAccountType: isOfficeExempt ? 'office' : (userData.accountType || 'user'),
      publisherVerified: isOfficeExempt ? (officeData?.isVerified === true) : (userData.isVerified === true),
      status,
      views: 0,
      isFeatured: false,
      createdAt: FieldValue.serverTimestamp(),
    };
    delete sanitized.featuredSubscriptionId;

    tx.set(adCounterRef, { lastNumber: nextNumber }, { merge: true });
    tx.set(propertyRef, sanitized);
    if (!isOfficeExempt) {
      tx.set(
        counterRef,
        {
          uid,
          dayKey,
          timeZone: 'Asia/Baghdad',
          count: dailyUsedCount + 1,
          lastPropertyId: propertyRef.id,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
    }
    tx.set(idemRef, {
      uid,
      propertyId: propertyRef.id,
      adNumber: nextNumber,
      status,
      dayKey,
      createdAt: FieldValue.serverTimestamp(),
    });

    return {
      ok: true,
      idempotentReplay: false,
      propertyId: propertyRef.id,
      adNumber: nextNumber,
      status,
      isOfficeExempt,
      dailyLimit: policy.dailyLimit,
      dailyUsedCount: isOfficeExempt ? 0 : dailyUsedCount + 1,
      dailyRemaining: isOfficeExempt || policy.dailyLimit === null
        ? null
        : Math.max(0, policy.dailyLimit - (dailyUsedCount + 1)),
      resetAtIso: decision.resetAtIso,
    };
  });
}

async function adminGetPublishLimitsCore(req, deps = {}) {
  const db = dbInstance(deps.db);
  const callerUid = requireAuth(req);
  await requireAdmin(db, callerUid);

  const [globalSnap, overridesSnap, auditSnap] = await Promise.all([
    db.doc(GLOBAL_POLICY_DOC).get(),
    db.collection(USER_LIMITS_COL).limit(100).get(),
    db.collection(AUDIT_COL).orderBy('createdAt', 'desc').limit(30).get(),
  ]);

  return {
    globalPolicy: globalSnap.exists
      ? globalSnap.data()
      : { enabled: false, dailyLimit: null, activeLimit: null },
    overrides: overridesSnap.docs.map((doc) => ({ uid: doc.id, ...doc.data() })),
    auditLogs: auditSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() })),
  };
}

async function adminUpdateGlobalPublishLimitCore(req, deps = {}) {
  const db = dbInstance(deps.db);
  const callerUid = requireAuth(req);
  await requireAdmin(db, callerUid);

  const d = req.data || {};
  const enabled = d.enabled === true;
  let dailyLimit = null;
  let activeLimit = null;
  try {
    dailyLimit = normalizeLimitValue(d.dailyLimit, { allowNull: true });
    activeLimit = normalizeLimitValue(d.activeLimit, { allowNull: true });
  } catch (_) {
    throw new HttpsError('invalid-argument', 'قيمة الحد غير صالحة (يجب أن تكون عدداً صحيحاً بين 1 و10000 أو بدون حد).');
  }

  const next = {
    enabled,
    dailyLimit,
    activeLimit,
    timeZone: 'Asia/Baghdad',
    updatedBy: callerUid,
    updatedAt: FieldValue.serverTimestamp(),
  };

  await Promise.all([
    db.doc(GLOBAL_POLICY_DOC).set(next, { merge: true }),
    db.collection(AUDIT_COL).add({
      action: 'update_global_policy',
      actorUid: callerUid,
      enabled,
      dailyLimit,
      activeLimit,
      createdAt: FieldValue.serverTimestamp(),
    }),
  ]);

  return { ok: true, globalPolicy: { enabled, dailyLimit, activeLimit } };
}

async function adminSetUserPublishLimitCore(req, deps = {}) {
  const db = dbInstance(deps.db);
  const callerUid = requireAuth(req);
  await requireAdmin(db, callerUid);

  const d = req.data || {};
  const targetUid = (d.targetUid || '').toString().trim();
  if (!targetUid) {
    throw new HttpsError('invalid-argument', 'معرّف المستخدم مطلوب.');
  }

  const resetToGlobal = d.resetToGlobal === true;
  if (resetToGlobal) {
    await Promise.all([
      db.doc(`${USER_LIMITS_COL}/${targetUid}`).delete(),
      db.collection(AUDIT_COL).add({
        action: 'reset_user_policy_to_global',
        actorUid: callerUid,
        targetUid,
        createdAt: FieldValue.serverTimestamp(),
      }),
    ]);
    return { ok: true, targetUid, source: 'global' };
  }

  const unlimited = d.unlimited === true;
  let dailyLimit = null;
  let activeLimit = null;
  if (!unlimited) {
    try {
      dailyLimit = normalizeLimitValue(d.dailyLimit, { allowNull: true });
      activeLimit = normalizeLimitValue(d.activeLimit, { allowNull: true });
    } catch (_) {
      throw new HttpsError('invalid-argument', 'قيمة الحد المخصص غير صالحة.');
    }
  }

  const payload = {
    uid: targetUid,
    enabled: true,
    unlimited,
    dailyLimit,
    activeLimit,
    note: (d.note || '').toString().trim().slice(0, 300),
    updatedBy: callerUid,
    updatedAt: FieldValue.serverTimestamp(),
  };

  await Promise.all([
    db.doc(`${USER_LIMITS_COL}/${targetUid}`).set(payload, { merge: true }),
    db.collection(AUDIT_COL).add({
      action: 'set_user_custom_policy',
      actorUid: callerUid,
      targetUid,
      unlimited,
      dailyLimit,
      activeLimit,
      note: payload.note,
      createdAt: FieldValue.serverTimestamp(),
    }),
  ]);

  return { ok: true, targetUid, source: 'user_custom', unlimited, dailyLimit, activeLimit };
}

exports.getPropertyPublishQuota = onCall((req) => getPropertyPublishQuotaCore(req));
exports.publishPropertyWithLimit = onCall((req) => publishPropertyWithLimitCore(req));
exports.adminGetPublishLimits = onCall((req) => adminGetPublishLimitsCore(req));
exports.adminUpdateGlobalPublishLimit = onCall((req) => adminUpdateGlobalPublishLimitCore(req));
exports.adminSetUserPublishLimit = onCall((req) => adminSetUserPublishLimitCore(req));

exports._cores = {
  getPropertyPublishQuotaCore,
  publishPropertyWithLimitCore,
  adminGetPublishLimitsCore,
  adminUpdateGlobalPublishLimitCore,
  adminSetUserPublishLimitCore,
};
