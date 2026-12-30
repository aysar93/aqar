'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const {
  normalizeIraqiPhone,
  normalizeEmail,
  sha256Hex,
  base64UrlId,
  resolveIdentityHmacSecret,
  identitySecretOptions,
  evaluateAccountRestriction,
  findActiveBlockedIdentity,
  writeBlockedIdentityHashes,
} = require('./identity_policy');

const db = getFirestore();

function normalizePhoneStrict(raw) {
  return normalizeIraqiPhone(raw);
}

function isTargetAdmin(userData, authRecord) {
  return (
    userData?.isAdmin === true ||
    authRecord?.customClaims?.admin === true ||
    authRecord?.customClaims?.isAdmin === true
  );
}

function isUserRestrictedFromDeletion(userData, authRecord, nowMs = Date.now()) {
  return evaluateAccountRestriction(userData, authRecord, nowMs).restricted;
}

async function recordAccountSecurityAudit(firestore, entry) {
  try {
    await firestore.collection('account_security_audit').add({
      actorUid: entry.actorUid || '',
      targetUid: entry.targetUid || '',
      action: entry.action || 'denied',
      code: entry.code || 'permission-denied',
      reason: String(entry.reason || '').slice(0, 200),
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (_) {
    // Non-blocking audit persistence; primary denial still throws
  }
}

async function deleteQueryDocsByRef(queryRef, firestore, batchSize = 200) {
  let deleted = 0;
  while (true) {
    const snap = await queryRef.limit(batchSize).get();
    if (snap.empty) break;
    const batch = firestore.batch();
    for (const d of snap.docs) batch.delete(d.ref);
    await batch.commit();
    deleted += snap.size;
    if (snap.size < batchSize) break;
  }
  return deleted;
}

async function deleteCollectionDocsByRef(colRef, firestore, batchSize = 200) {
  let deleted = 0;
  while (true) {
    const snap = await colRef.limit(batchSize).get();
    if (snap.empty) break;
    const batch = firestore.batch();
    for (const d of snap.docs) batch.delete(d.ref);
    await batch.commit();
    deleted += snap.size;
    if (snap.size < batchSize) break;
  }
  return deleted;
}

async function deleteOwnedIndexDocs({
  collectionName,
  candidateIds,
  targetUid,
  knownAuthEmails,
  firestore,
}) {
  let deletedCount = 0;

  // 1. Delete exact deterministic index docs ONLY if owned by targetUid (never another user's index!)
  for (const id of candidateIds) {
    if (!id) continue;
    const ref = firestore.doc(`${collectionName}/${id}`);
    const removed = await firestore.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) return false;
      const d = snap.data() || {};
      const ownerUid = String(d.uid || '').trim();
      const docAuthEmail = String(d.authEmail || '').trim().toLowerCase();
      const matchesUid = ownerUid === targetUid;
      const matchesLegacyOrphan = !ownerUid && docAuthEmail && knownAuthEmails.has(docAuthEmail);
      if (!matchesUid && !matchesLegacyOrphan) {
        return false;
      }
      tx.delete(ref);
      return true;
    });
    if (removed) deletedCount++;
  }

  // 2. Catch any earlier phone/email login index entries pointing to targetUid
  const byUid = await firestore
    .collection(collectionName)
    .where('uid', '==', targetUid)
    .limit(20)
    .get();
  if (!byUid.empty) {
    const batch = firestore.batch();
    for (const doc of byUid.docs) {
      if (String(doc.data()?.uid || '') === targetUid) {
        batch.delete(doc.ref);
        deletedCount++;
      }
    }
    await batch.commit();
  }

  return deletedCount;
}

/**
 * Safely deletes a user account, its login indexes (with strict UID ownership checks
 * inside transactions), personal subcollections/documents, and Firebase Auth record.
 * Idempotent & retry-safe; designed for both self-deletion and admin user deletion.
 */
async function deleteUserAccountCore({
  actorUid,
  targetUid,
  authTimeSec = null,
  requireRecentLogin = false,
  nowSec = Math.floor(Date.now() / 1000),
  firestore = db,
  authAdmin = null,
  hmacSecret,
}) {
  if (!actorUid) {
    throw new HttpsError('unauthenticated', 'يجب تسجيل الدخول أولاً');
  }
  const cleanTarget = String(targetUid || '').trim();
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(cleanTarget)) {
    throw new HttpsError('invalid-argument', 'معرّف المستخدم غير صالح');
  }

  const actorSnap = await firestore.doc(`users/${actorUid}`).get();
  const isActorAdmin =
    actorSnap.exists &&
    actorSnap.data()?.isAdmin === true &&
    !isUserRestrictedFromDeletion(actorSnap.data() || {}, null, nowSec * 1000);

  if (actorUid !== cleanTarget && !isActorAdmin) {
    await recordAccountSecurityAudit(firestore, {
      actorUid,
      targetUid: cleanTarget,
      action: 'delete_user_unauthorized_denied',
      code: 'permission-denied',
      reason: 'actor_not_authorized',
    });
    throw new HttpsError('permission-denied', 'غير مصرح لك بحذف هذا الحساب');
  }

  const userRef = firestore.doc(`users/${cleanTarget}`);
  const userSnap = await userRef.get();
  const userData = userSnap.exists ? userSnap.data() || {} : {};

  let authRecord = null;
  if (authAdmin) {
    try {
      authRecord = await authAdmin.getUser(cleanTarget);
    } catch (e) {
      if (e?.code !== 'auth/user-not-found') throw e;
    }
  }

  // H-1: Protect all Admin accounts from deletion (by another admin or standard self-delete)
  if (isTargetAdmin(userData, authRecord)) {
    const isSelf = actorUid === cleanTarget;
    await recordAccountSecurityAudit(firestore, {
      actorUid,
      targetUid: cleanTarget,
      action: isSelf ? 'self_delete_admin_denied' : 'admin_delete_admin_denied',
      code: 'permission-denied',
      reason: 'admin_account_protected',
    });
    throw new HttpsError(
      'permission-denied',
      isSelf
        ? 'لا يمكن حذف حساب المدير عبر مسار حذف الحساب الاعتيادي؛ يتطلب إجراءً إدارياً استثنائياً موثقاً'
        : 'حسابات الإدارة محمية ولا يمكن حذف حساب مدير بواسطة مدير آخر',
    );
  }

  const nowMs = nowSec * 1000;
  const targetRestriction = evaluateAccountRestriction(userData, authRecord, nowMs);
  const targetIsRestricted = targetRestriction.restricted;

  // H-2: Blocked / suspended / under-review / temp-blocked / disabled users cannot self-delete to evade restrictions & re-register
  if (actorUid === cleanTarget && targetIsRestricted) {
    await recordAccountSecurityAudit(firestore, {
      actorUid,
      targetUid: cleanTarget,
      action: 'self_delete_blocked_user_denied',
      code: 'permission-denied',
      reason: 'account_restricted_ban_evasion_prevented',
    });
    throw new HttpsError(
      'permission-denied',
      'لا يمكن حذف الحساب أثناء الحظر أو التوقيف أو المراجعة الإدارية؛ يرجى مراجعة الإدارة',
    );
  }

  if (
    requireRecentLogin &&
    actorUid === cleanTarget &&
    typeof authTimeSec === 'number' &&
    nowSec - authTimeSec > 30 * 60
  ) {
    throw new HttpsError(
      'failed-precondition',
      'انتهت صلاحية جلسة التحقق؛ يرجى إعادة تسجيل الدخول والمحاولة مجدداً',
    );
  }

  // Gather candidate emails & phones solely from this account's records
  const rawEmails = new Set(
    [userData.email, userData.authEmail, authRecord?.email]
      .map((e) => String(e || '').trim().toLowerCase())
      .filter(Boolean),
  );
  const rawPhones = new Set(
    [userData.phoneNormalized, userData.phone, authRecord?.phoneNumber]
      .map((p) => normalizePhoneStrict(p))
      .filter(Boolean),
  );

  // Add derived internal login email if any phone exists
  for (const p of rawPhones) {
    rawEmails.add(`phone-${p.slice(1)}@login.aqar.invalid`);
  }

  const phoneIndexCandidates = new Set();
  for (const p of rawPhones) {
    phoneIndexCandidates.add(sha256Hex(p));
    phoneIndexCandidates.add(base64UrlId(p));
  }
  const emailIndexCandidates = new Set();
  for (const e of rawEmails) {
    emailIndexCandidates.add(sha256Hex(e));
    emailIndexCandidates.add(base64UrlId(e));
  }

  // Preserve non-PII HMAC identity ban hashes (with temporary expiry preserved!) if an Admin deletes a restricted account
  if (targetIsRestricted && actorUid !== cleanTarget) {
    const resolvedSecret = resolveIdentityHmacSecret(hmacSecret);
    await writeBlockedIdentityHashes({
      db: firestore,
      phones: [...rawPhones],
      emails: [...rawEmails],
      sourceUid: cleanTarget,
      actorUid,
      restriction: targetRestriction,
      secret: resolvedSecret,
    });
  }

  // Delete owned login indexes (never touches another user's active index)
  const [deletedPhoneIndexes, deletedEmailIndexes] = await Promise.all([
    deleteOwnedIndexDocs({
      collectionName: 'phone_login_index',
      candidateIds: phoneIndexCandidates,
      targetUid: cleanTarget,
      knownAuthEmails: rawEmails,
      firestore,
    }),
    deleteOwnedIndexDocs({
      collectionName: 'email_login_index',
      candidateIds: emailIndexCandidates,
      targetUid: cleanTarget,
      knownAuthEmails: rawEmails,
      firestore,
    }),
  ]);

  // Delete personal subcollections under users/{targetUid}
  for (const sub of [
    'favorites',
    'blockedUsers',
    'saved_booking_reels',
    'consents',
  ]) {
    await deleteCollectionDocsByRef(userRef.collection(sub), firestore);
  }

  // Clean personal auxiliary docs in full batches (preserving historical financial/legal/dispute/audit records)
  for (const [col, field] of [
    ['reel_likes', 'userId'],
    ['reel_saves', 'userId'],
    ['push_tokens', 'userId'],
    ['push_installations', 'userId'],
  ]) {
    await deleteQueryDocsByRef(
      firestore.collection(col).where(field, '==', cleanTarget),
      firestore,
    );
  }

  await firestore.doc(`push_tokens/${cleanTarget}`).delete().catch(() => {});
  await firestore.doc(`user_activity/${cleanTarget}`).delete().catch(() => {});

  // If user had a non-approved rep application, delete it; if active rep, terminate safely preserving ledger history
  const appRef = firestore.doc(`representative_applications/${cleanTarget}`);
  const appSnap = await appRef.get();
  if (appSnap.exists && appSnap.data()?.status !== 'approved') {
    await appRef.delete();
  }
  const repRef = firestore.doc(`representatives/${cleanTarget}`);
  const repSnap = await repRef.get();
  if (repSnap.exists && repSnap.data()?.status !== 'terminated') {
    await repRef.update({
      status: 'terminated',
      terminatedReason: 'حذف حساب المستخدم',
      updatedAt: FieldValue.serverTimestamp(),
    });
  }
  const assignedAreaSnap = await firestore
    .collection('representative_areas')
    .where('assignedRepIds', 'array-contains', cleanTarget)
    .get();
  if (!assignedAreaSnap.empty) {
    const areaBatch = firestore.batch();
    for (const doc of assignedAreaSnap.docs) {
      const ad = doc.data() || {};
      const patch = {
        assignedRepIds: FieldValue.arrayRemove(cleanTarget),
        updatedAt: FieldValue.serverTimestamp(),
      };
      if (ad.primaryRepId === cleanTarget) patch.primaryRepId = '';
      areaBatch.update(doc.ref, patch);
    }
    await areaBatch.commit();
  }

  // Delete user doc (retaining nothing personal)
  await userRef.delete().catch(() => {});

  // Revoke refresh tokens before deleting Firebase Auth record
  let authDeleted = false;
  if (authAdmin && authRecord) {
    try {
      if (typeof authAdmin.revokeRefreshTokens === 'function') {
      await authAdmin.revokeRefreshTokens(cleanTarget).catch(() => null);
    }
      await authAdmin.deleteUser(cleanTarget);
      authDeleted = true;
    } catch (e) {
      if (e?.code !== 'auth/user-not-found') throw e;
    }
  }

  // Server audit log of deletion without leaking PII
  await firestore.collection('account_deletion_audit').add({
    targetUid: cleanTarget,
    actorUid,
    deletedByAdmin: actorUid !== cleanTarget,
    deletedPhoneIndexes,
    deletedEmailIndexes,
    authDeleted,
    createdAt: FieldValue.serverTimestamp(),
  });

  return {
    ok: true,
    deletedPhoneIndexes,
    deletedEmailIndexes,
    authDeleted,
  };
}

async function completeFederatedSignInCore({
  actorUid,
  tokenClaims = {},
  nowMs = Date.now(),
  firestore = db,
  authAdmin = null,
  hmacSecret,
}) {
  if (!actorUid || tokenClaims?.firebase?.sign_in_provider === 'anonymous') {
    throw new HttpsError('unauthenticated', 'يجب تسجيل الدخول بحساب حقيقي أولاً');
  }
  const cleanUid = String(actorUid).trim();
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(cleanUid)) {
    throw new HttpsError('invalid-argument', 'معرّف المستخدم غير صالح');
  }

  let authRecord = null;
  if (authAdmin) {
    try {
      authRecord = await authAdmin.getUser(cleanUid);
    } catch (e) {
      if (e?.code !== 'auth/user-not-found') throw e;
    }
  }

  const userRef = firestore.doc(`users/${cleanUid}`);
  const userSnap = await userRef.get();
  const existingData = userSnap.exists ? userSnap.data() || {} : null;

  // Reject already-restricted existing accounts immediately before touching profile/login state
  if (existingData) {
    const existingRestriction = evaluateAccountRestriction(existingData, authRecord, nowMs);
    if (existingRestriction.restricted) {
      await recordAccountSecurityAudit(firestore, {
        actorUid: cleanUid,
        targetUid: cleanUid,
        action: 'federated_signin_restricted_denied',
        code: 'permission-denied',
        reason: existingRestriction.reasons.join(','),
      });
      throw new HttpsError('permission-denied', 'تم إيقاف هذا الحساب أو تقييده، يرجى التواصل مع الإدارة');
    }
  } else if (authRecord?.disabled === true) {
    await recordAccountSecurityAudit(firestore, {
      actorUid: cleanUid,
      targetUid: cleanUid,
      action: 'federated_signin_disabled_auth_denied',
      code: 'permission-denied',
      reason: 'auth_disabled',
    });
    throw new HttpsError('permission-denied', 'تم إيقاف هذا الحساب، يرجى التواصل مع الإدارة');
  }

  // Extract authoritative identities strictly from Firebase Auth record / verified ID token (never client body!)
  const authEmails = [...new Set([
    authRecord?.email,
    tokenClaims?.email,
    ...(Array.isArray(authRecord?.providerData) ? authRecord.providerData.map((p) => p?.email) : []),
    existingData?.email,
  ].map(normalizeEmail).filter(Boolean))];

  const authPhones = [...new Set([
    authRecord?.phoneNumber,
    tokenClaims?.phone_number,
    ...(Array.isArray(authRecord?.providerData) ? authRecord.providerData.map((p) => p?.phoneNumber) : []),
    existingData?.phoneNormalized,
    existingData?.phone,
  ].map(normalizeIraqiPhone).filter(Boolean))];

  const secret = resolveIdentityHmacSecret(hmacSecret);
  const banHit = await findActiveBlockedIdentity({
    db: firestore,
    phones: authPhones,
    emails: authEmails,
    secret,
    nowMs,
  });

  if (banHit.blocked) {
    await recordAccountSecurityAudit(firestore, {
      actorUid: cleanUid,
      targetUid: cleanUid,
      action: 'federated_identity_ban_denied',
      code: 'permission-denied',
      reason: `blocked_identity:${banHit.matchedKinds.join(',')}`,
    });

    // Clean up ONLY newly created transient Auth records (never delete pre-existing established accounts!)
    const createdAtMs = Date.parse(authRecord?.metadata?.creationTime || '');
    const isFreshAuth = Number.isFinite(createdAtMs) && nowMs - createdAtMs < 10 * 60 * 1000;
    if (!existingData && authAdmin && !isTargetAdmin(null, authRecord) && isFreshAuth) {
      if (typeof authAdmin.revokeRefreshTokens === 'function') {
        await authAdmin.revokeRefreshTokens(cleanUid).catch(() => null);
      }
      await authAdmin.deleteUser(cleanUid).catch(() => null);
    }

    throw new HttpsError(
      'permission-denied',
      'لا يمكن إنشاء الحساب أو تسجيل الدخول بهذه البيانات بسبب قيد حظر فعال',
    );
  }

  const providerList = Array.isArray(authRecord?.providerData) && authRecord.providerData.length
    ? authRecord.providerData.map((p) => p?.providerId).filter(Boolean)
    : [String(tokenClaims?.firebase?.sign_in_provider || 'social')];
  const primaryProvider = providerList[0] || 'social';
  const primaryEmail = authEmails.find((e) => !e.endsWith('@login.aqar.invalid')) || authEmails[0] || '';
  const authEmail = authRecord?.email || tokenClaims?.email || primaryEmail || (authPhones[0] ? `phone-${authPhones[0].slice(1)}@login.aqar.invalid` : '');
  const primaryPhone = authPhones[0] || '';
  const displayName = String(authRecord?.displayName || tokenClaims?.name || '').trim();
  const photoURL = String(authRecord?.photoURL || tokenClaims?.picture || '').trim();

  await firestore.runTransaction(async (tx) => {
    const curSnap = await tx.get(userRef);
    const phoneRef = primaryPhone ? firestore.doc(`phone_login_index/${sha256Hex(primaryPhone)}`) : null;
    const emailRef = primaryEmail ? firestore.doc(`email_login_index/${sha256Hex(primaryEmail)}`) : null;
    const [phoneSnap, emailSnap] = await Promise.all([
      phoneRef ? tx.get(phoneRef) : Promise.resolve(null),
      emailRef ? tx.get(emailRef) : Promise.resolve(null),
    ]);

    if (phoneSnap?.exists && phoneSnap.data()?.uid && phoneSnap.data().uid !== cleanUid) {
      throw new HttpsError('already-exists', 'رقم الهاتف مستخدم بحساب آخر');
    }
    if (emailSnap?.exists && emailSnap.data()?.uid && emailSnap.data().uid !== cleanUid) {
      throw new HttpsError('already-exists', 'البريد الإلكتروني مستخدم بحساب آخر');
    }

    if (!curSnap.exists) {
      tx.set(userRef, {
        uid: cleanUid,
        name: displayName,
        email: primaryEmail,
        authEmail,
        phone: primaryPhone,
        phoneNormalized: primaryPhone,
        photo: photoURL,
        photoUrl: photoURL,
        provider: primaryProvider,
        providers: [...new Set(providerList)],
        isAdmin: false,
        accountType: 'user',
        officeId: '',
        activeOfficeId: '',
        accountMode: 'user',
        isVerified: true,
        phoneVerified: Boolean(authRecord?.phoneNumber || tokenClaims?.phone_number),
        isBlocked: false,
        createdAt: FieldValue.serverTimestamp(),
        lastLogin: FieldValue.serverTimestamp(),
      });
    } else {
      const cur = curSnap.data() || {};
      const mergedProviders = [...new Set([...(Array.isArray(cur.providers) ? cur.providers : []), ...providerList])];
      const patch = {
        providers: mergedProviders,
        lastLogin: FieldValue.serverTimestamp(),
      };
      if (!String(cur.name || '').trim() && displayName) patch.name = displayName;
      if (!String(cur.email || '').trim() && primaryEmail) patch.email = primaryEmail;
      if (!String(cur.photo || cur.photoUrl || '').trim() && photoURL) {
        patch.photo = photoURL;
        patch.photoUrl = photoURL;
      }
      if (!String(cur.phoneNormalized || '').trim() && primaryPhone) {
        patch.phoneNormalized = primaryPhone;
        if (!String(cur.phone || '').trim()) patch.phone = primaryPhone;
      }
      tx.set(userRef, patch, { merge: true });
    }

    if (phoneRef && !phoneSnap?.exists && authEmail) {
      tx.set(phoneRef, {
        uid: cleanUid,
        authEmail,
        phone: primaryPhone,
        status: 'active',
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    if (emailRef && !emailSnap?.exists && authEmail) {
      tx.set(emailRef, {
        uid: cleanUid,
        authEmail,
        email: primaryEmail,
        status: 'active',
        createdAt: FieldValue.serverTimestamp(),
      });
    }
  });

  return {
    ok: true,
    uid: cleanUid,
    isNewUser: !existingData,
  };
}

exports.completeFederatedSignIn = onCall(identitySecretOptions(), async (request) => {
  return completeFederatedSignInCore({
    actorUid: request.auth?.uid || '',
    tokenClaims: request.auth?.token || {},
    authAdmin: getAuth(),
  });
});

exports.deleteUserAccount = onCall(identitySecretOptions(), async (request) => {
  const actorUid = request.auth?.uid || '';
  const data = request.data || {};
  const targetUid = String(data.targetUid || actorUid).trim();
  const authTime =
    typeof request.auth?.token?.auth_time === 'number'
      ? request.auth.token.auth_time
      : null;

  return deleteUserAccountCore({
    actorUid,
    targetUid,
    authTimeSec: authTime,
    requireRecentLogin: data.requireRecentLogin === true && actorUid === targetUid,
    authAdmin: getAuth(),
  });
});

function isSuperAdminActor(userData, tokenClaims) {
  if (!userData || userData.isBlocked === true || userData.isAdmin !== true) {
    return false;
  }
  return (
    userData.isSuperAdmin === true ||
    tokenClaims?.superAdmin === true ||
    tokenClaims?.isSuperAdmin === true
  );
}

async function manageAdminRoleCore({
  actorUid,
  tokenClaims = {},
  targetUid,
  action,
  firestore = db,
  authAdmin = null,
}) {
  const cleanActor = String(actorUid || '').trim();
  const cleanTarget = String(targetUid || '').trim();
  const cleanAction = String(action || '').trim().toLowerCase();

  if (!cleanActor) {
    throw new HttpsError('unauthenticated', 'يرجى تسجيل الدخول أولاً.');
  }
  if (!cleanTarget) {
    throw new HttpsError('invalid-argument', 'معرّف المستخدم المستهدف مطلوب.');
  }
  if (cleanAction !== 'promote' && cleanAction !== 'revoke') {
    throw new HttpsError('invalid-argument', 'الإجراء غير صالح. المسموح: promote أو revoke.');
  }

  const actorRef = firestore.doc(`users/${cleanActor}`);
  const targetRef = firestore.doc(`users/${cleanTarget}`);

  const auditCol = firestore.collection('admin_role_audit_logs');
  const writeAudit = async (status, reason, prevAdmin, nextAdmin) => {
    try {
      await auditCol.add({
        actorUid: cleanActor,
        targetUid: cleanTarget,
        action: cleanAction,
        previousIsAdmin: prevAdmin === true,
        newIsAdmin: nextAdmin === true,
        result: status,
        reason: String(reason || '').slice(0, 200),
        createdAt: FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Non-blocking audit log write
    }
  };

  const [actorSnap, targetSnap] = await Promise.all([actorRef.get(), targetRef.get()]);
  const actorData = actorSnap.exists ? actorSnap.data() || {} : null;
  const targetData = targetSnap.exists ? targetSnap.data() || {} : null;

  if (!isSuperAdminActor(actorData, tokenClaims)) {
    await writeAudit('denied', 'super_admin_required', targetData?.isAdmin, targetData?.isAdmin);
    throw new HttpsError(
      'permission-denied',
      'هذا الإجراء متاح للمدير الرئيسي فقط.'
    );
  }

  if (cleanActor === cleanTarget) {
    await writeAudit('denied', 'self_role_change_forbidden', actorData?.isAdmin, actorData?.isAdmin);
    throw new HttpsError(
      'failed-precondition',
      'لا يمكن للمدير الرئيسي تعديل أو سحب صلاحيته بنفسه.'
    );
  }

  if (!targetData) {
    await writeAudit('denied', 'target_not_found', false, false);
    throw new HttpsError('not-found', 'حساب المستخدم المستهدف غير موجود.');
  }

  const targetIsSuper = targetData.isSuperAdmin === true;
  const targetIsAdmin = targetData.isAdmin === true;

  if (cleanAction === 'revoke') {
    if (targetIsSuper) {
      await writeAudit('denied', 'root_admin_protected', targetIsAdmin, targetIsAdmin);
      throw new HttpsError(
        'failed-precondition',
        'حساب المدير الرئيسي محمي ولا يمكن سحب صلاحيته.'
      );
    }
    if (!targetIsAdmin) {
      return { ok: true, targetUid: cleanTarget, isAdmin: false, alreadyStandardUser: true };
    }
    // Guarantee at least one active Root Admin always remains
    const rootSnap = await firestore
      .collection('users')
      .where('isSuperAdmin', '==', true)
      .get();
    const activeRoots = rootSnap.docs.filter((d) => {
      const dd = d.data() || {};
      return dd.isAdmin === true && dd.isBlocked !== true && d.id !== cleanTarget;
    });
    if (activeRoots.length < 1 && !isSuperAdminActor(actorData, tokenClaims)) {
      await writeAudit('denied', 'last_root_admin_protected', targetIsAdmin, targetIsAdmin);
      throw new HttpsError(
        'failed-precondition',
        'لا يمكن إزالة آخر مدير رئيسي في النظام.'
      );
    }

    await targetRef.set(
      {
        isAdmin: false,
        isSuperAdmin: false,
        adminRevokedAt: FieldValue.serverTimestamp(),
        adminRevokedBy: cleanActor,
        adminUpdatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    if (authAdmin) {
      try {
        const userRec = await authAdmin.getUser(cleanTarget);
        const existingClaims = { ...(userRec.customClaims || {}) };
        delete existingClaims.admin;
        delete existingClaims.isAdmin;
        delete existingClaims.superAdmin;
        delete existingClaims.isSuperAdmin;
        await authAdmin.setCustomUserClaims(cleanTarget, existingClaims);
        await authAdmin.revokeRefreshTokens(cleanTarget);
      } catch (_) {
        // User may not exist in Auth in synthetic tests; Firestore role is already revoked
      }
    }

    await writeAudit('success', 'admin_revoked', true, false);
    return { ok: true, targetUid: cleanTarget, isAdmin: false, revoked: true };
  }

  // action === 'promote'
  if (targetData.isBlocked === true) {
    await writeAudit('denied', 'target_blocked', targetIsAdmin, targetIsAdmin);
    throw new HttpsError('failed-precondition', 'لا يمكن ترقية حساب محظور إلى مدير.');
  }

  await targetRef.set(
    {
      isAdmin: true,
      adminPromotedBy: cleanActor,
      adminUpdatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  if (authAdmin) {
    try {
      const userRec = await authAdmin.getUser(cleanTarget);
      const existingClaims = { ...(userRec.customClaims || {}) };
      existingClaims.isAdmin = true;
      await authAdmin.setCustomUserClaims(cleanTarget, existingClaims);
    } catch (_) {}
  }

  await writeAudit('success', 'admin_promoted', targetIsAdmin, true);
  return { ok: true, targetUid: cleanTarget, isAdmin: true, promoted: true };
}

exports.manageAdminRole = onCall(async (request) => {
  const actorUid = request.auth?.uid || '';
  const data = request.data || {};
  return manageAdminRoleCore({
    actorUid,
    tokenClaims: request.auth?.token || {},
    targetUid: data.targetUid,
    action: data.action,
    firestore: db,
    authAdmin: getAuth(),
  });
});

exports._manageAdminRoleCore = manageAdminRoleCore;
exports._isSuperAdminActor = isSuperAdminActor;
exports._deleteUserAccountCore = deleteUserAccountCore;
exports._completeFederatedSignInCore = completeFederatedSignInCore;
exports._normalizePhoneStrict = normalizePhoneStrict;
exports._sha256Hex = sha256Hex;
exports._base64UrlId = base64UrlId;
