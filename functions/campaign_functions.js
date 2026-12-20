'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');

const db = getFirestore();

const ALLOWED_EVENTS = Object.freeze({
  impression: 'impressionsCount',
  open: 'opensCount',
  click: 'clicksCount',
  submission: 'submissionsCount',
});

const ANALYTICS_ONLY_FIELDS = new Set([
  'impressionsCount',
  'opensCount',
  'clicksCount',
  'submissionsCount',
  'lastAnalyticsAt',
]);

function toMs(raw) {
  if (!raw) return null;
  if (typeof raw.toMillis === 'function') return raw.toMillis();
  if (typeof raw._seconds === 'number') return raw._seconds * 1000;
  if (typeof raw.seconds === 'number') return raw.seconds * 1000;
  return null;
}

function buildDedupKey({ campaignId, uid, eventType, sourceEntityId, nowMs }) {
  const safeEntity = String(sourceEntityId || '')
    .trim()
    .replace(/[^A-Za-z0-9_-]/g, '_')
    .slice(0, 64);

  if (eventType === 'submission') {
    const scope = safeEntity || 'self';
    return `${campaignId}_${uid}_submission_${scope}`;
  }
  if (eventType === 'click') {
    // At most 1 counted click per user per campaign per hour window
    const hourKey = Math.floor(nowMs / (60 * 60 * 1000));
    return `${campaignId}_${uid}_click_${hourKey}`;
  }
  // At most 1 counted impression/open per user per campaign per UTC day
  const utcDay = new Date(nowMs).toISOString().slice(0, 10);
  return `${campaignId}_${uid}_${eventType}_${utcDay}`;
}

/**
 * Trusted, idempotent, concurrency-safe server path for promo_campaigns analytics.
 * Prevents direct client manipulation, enforces published schedule windows,
 * and deduplicates concurrent or repeated event increments atomically.
 */
async function recordCampaignAnalyticsCore({
  uid,
  campaignId,
  eventType,
  sourceEntityId = '',
  nowMs = Date.now(),
  firestore = db,
}) {
  if (!uid) {
    throw new HttpsError('unauthenticated', 'تسجيل الدخول مطلوب');
  }
  const cleanId = String(campaignId || '').trim();
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(cleanId)) {
    throw new HttpsError('invalid-argument', 'معرّف الحملة غير صالح');
  }
  const counterField = ALLOWED_EVENTS[eventType];
  if (!counterField) {
    throw new HttpsError('invalid-argument', 'نوع الحدث غير صالح');
  }

  const dedupId = buildDedupKey({
    campaignId: cleanId,
    uid,
    eventType,
    sourceEntityId,
    nowMs,
  });

  const userRef = firestore.doc(`users/${uid}`);
  const campRef = firestore.doc(`promo_campaigns/${cleanId}`);
  const dedupRef = firestore.doc(`promo_campaign_event_dedup/${dedupId}`);

  return firestore.runTransaction(async (tx) => {
    const [userSnap, campSnap, dedupSnap] = await Promise.all([
      tx.get(userRef),
      tx.get(campRef),
      tx.get(dedupRef),
    ]);

    if (!userSnap.exists || userSnap.data()?.isBlocked === true) {
      throw new HttpsError('permission-denied', 'الحساب غير نشط أو محظور');
    }
    if (!campSnap.exists) {
      throw new HttpsError('not-found', 'الحملة غير موجودة');
    }

    const camp = campSnap.data() || {};
    if (camp.status !== 'published') {
      return { ok: true, counted: false, reason: 'not_published' };
    }

    const startMs = toMs(camp.startAt);
    const endMs = toMs(camp.endAt);
    if (startMs !== null && nowMs < startMs) {
      return { ok: true, counted: false, reason: 'not_started' };
    }
    if (endMs !== null && nowMs > endMs) {
      return { ok: true, counted: false, reason: 'expired' };
    }

    if (dedupSnap.exists) {
      return { ok: true, counted: false, duplicate: true };
    }

    // For join_representative submissions, verify an application doc actually exists for this user.
    if (
      eventType === 'submission' &&
      camp.actionType === 'join_representative' &&
      !String(sourceEntityId || '').trim()
    ) {
      const appSnap = await tx.get(
        firestore.doc(`representative_applications/${uid}`),
      );
      if (!appSnap.exists) {
        throw new HttpsError(
          'failed-precondition',
          'لا يوجد طلب انضمام مسجل لتأكيد التحويل',
        );
      }
    }

    tx.create(dedupRef, {
      campaignId: cleanId,
      uid,
      eventType,
      sourceEntityId: String(sourceEntityId || '').trim() || null,
      createdAtMs: nowMs,
      createdAt: FieldValue.serverTimestamp(),
    });

    tx.update(campRef, {
      [counterField]: FieldValue.increment(1),
      lastAnalyticsAt: FieldValue.serverTimestamp(),
    });

    return { ok: true, counted: true, field: counterField };
  });
}

exports.recordCampaignAnalytics = onCall(async (request) => {
  const uid = request.auth?.uid || '';
  const data = request.data || {};
  return recordCampaignAnalyticsCore({
    uid,
    campaignId: data.campaignId,
    eventType: data.eventType,
    sourceEntityId: data.sourceEntityId || '',
  });
});

/**
 * Audit trail for sensitive promo_campaigns admin operations (create, edit, status change, delete).
 * Pure analytics counter updates are intentionally skipped to keep audit logs clean.
 */
exports.onPromoCampaignWritten = onDocumentWritten(
  'promo_campaigns/{campaignId}',
  async (event) => {
    const campaignId = event.params.campaignId;
    const before = event.data?.before?.exists ? event.data.before.data() : null;
    const after = event.data?.after?.exists ? event.data.after.data() : null;

    let action = 'updated';
    const changedFields = [];
    if (!before && after) {
      action = 'created';
    } else if (before && !after) {
      action = 'deleted';
    } else if (before && after) {
      const allKeys = new Set([...Object.keys(before), ...Object.keys(after)]);
      for (const k of allKeys) {
        if (ANALYTICS_ONLY_FIELDS.has(k)) continue;
        if (JSON.stringify(before[k]) !== JSON.stringify(after[k])) {
          changedFields.push(k);
        }
      }
      if (changedFields.length === 0) return null;
      if (before.status !== after.status) {
        action = `status_${after.status}`;
      }
    }

    await db.collection('promo_campaign_audit_logs').add({
      campaignId,
      action,
      changedFields,
      actorUid: after?.createdByUid || before?.createdByUid || null,
      statusBefore: before?.status || null,
      statusAfter: after?.status || null,
      title: after?.title || before?.title || '',
      createdAt: FieldValue.serverTimestamp(),
    });
    return null;
  },
);

exports._recordCampaignAnalyticsCore = recordCampaignAnalyticsCore;
