'use strict';

const crypto = require('crypto');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');

const db = getFirestore();

function sha256Hex(value) {
  return crypto.createHash('sha256').update(String(value)).digest('hex');
}

function base64UrlId(value) {
  return Buffer.from(String(value).trim().toLowerCase(), 'utf8')
    .toString('base64url')
    .replace(/=/g, '');
}

function normalizePhoneStrict(raw) {
  const localizedDigits = {
    '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4',
    '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
    '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4',
    '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
  };
  let digits = String(raw || '')
    .split('')
    .map((c) => localizedDigits[c] || c)
    .join('')
    .replace(/[^0-9]/g, '');
  if (digits.startsWith('00964')) digits = digits.slice(5);
  else if (digits.startsWith('964')) digits = digits.slice(3);
  else if (digits.startsWith('0')) digits = digits.slice(1);
  return /^7\d{9}$/.test(digits) ? `+964${digits}` : null;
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
    actorSnap.data()?.isBlocked !== true;

  if (actorUid !== cleanTarget && !isActorAdmin) {
    throw new HttpsError('permission-denied', 'غير مصرح لك بحذف هذا الحساب');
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

  // Clean personal auxiliary docs (preserving historical financial/audit records)
  for (const [col, field] of [
    ['reel_likes', 'userId'],
    ['reel_saves', 'userId'],
    ['push_tokens', 'userId'],
    ['push_installations', 'userId'],
  ]) {
    const snap = await firestore
      .collection(col)
      .where(field, '==', cleanTarget)
      .limit(200)
      .get();
    if (!snap.empty) {
      const b = firestore.batch();
      for (const d of snap.docs) b.delete(d.ref);
      await b.commit();
    }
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

  // Delete user doc (retaining nothing personal)
  await userRef.delete().catch(() => {});

  // Delete Firebase Auth account last so retries remain authorized until all indexes & docs are clean
  let authDeleted = false;
  if (authAdmin && authRecord) {
    try {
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

exports.deleteUserAccount = onCall(async (request) => {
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

exports._deleteUserAccountCore = deleteUserAccountCore;
exports._normalizePhoneStrict = normalizePhoneStrict;
exports._sha256Hex = sha256Hex;
exports._base64UrlId = base64UrlId;
