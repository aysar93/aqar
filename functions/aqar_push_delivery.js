'use strict';

const crypto = require('node:crypto');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const logger = require('firebase-functions/logger');

const PERMANENT_ERRORS = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
]);

const DATA_KEYS = [
  'type',
  'bookingId',
  'venueId',
  'propertyId',
  'officeId',
  'chatId',
  'messageId',
  'commentId',
  'replyId',
  'requestId',
  'subscriptionId',
  'unreadCount',
];

function hash(value) {
  return crypto.createHash('sha256').update(String(value)).digest('hex');
}

function validId(value) {
  return typeof value === 'string' && value.length > 0 && value.length <= 128 && !value.includes('/');
}

function timestampMillis(value) {
  if (!value) return 0;
  if (typeof value.toMillis === 'function') return value.toMillis();
  if (typeof value === 'number' && Number.isFinite(value)) return value;
  return 0;
}

/**
 * Determines whether a Firestore write on `notifications/{notificationId}` represents
 * a new deliverable push event, returning a deterministic deduplication key.
 * Returns null for internal items, read-acknowledgements, deletes, or duplicate writes.
 */
function resolvePushEvent(after, before, notificationId) {
  if (!after || !validId(notificationId)) return null;
  if (after.deliveryType === 'internal') return null;
  if (after.isDismissed === true) return null;
  if (!validId(after.userId) || after.userId === 'all') return null;

  const readBy = Array.isArray(after.readBy) ? after.readBy : [];
  if (readBy.includes(after.userId)) return null;

  if (after.type === 'chat_message') {
    if (!validId(after.chatId)) return null;
    if (after.unreadCount === 0) return null;
    if (before) {
      // Collapsed chat notification doc (`chat_{chatId}_{userId}`):
      // Skip read-ack or no-op updates; deliver only when a newer message arrived.
      if (validId(after.messageId) && before.messageId === after.messageId) return null;
      if (!validId(after.messageId)) {
        const prevUnread = Number(before.unreadCount || 0);
        const nextUnread = Number(after.unreadCount || 0);
        const sameText = before.message === after.message && before.title === after.title;
        if (sameText && nextUnread <= prevUnread) return null;
      }
    }
    const versionPart = validId(after.messageId)
      ? after.messageId
      : `u${timestampMillis(after.updatedAt) || timestampMillis(after.createdAt)}_${Number(after.unreadCount || 1)}`;
    const identity = ['chat', after.chatId, versionPart, after.userId];
    return { ...after, notificationId, key: hash(JSON.stringify(identity)) };
  }

  // Non-chat notifications MUST only fire on initial creation, never on read/edit updates.
  if (before) return null;

  const identity =
    after.type === 'booking'
      ? ['booking', notificationId, after.userId]
      : after.type === 'comment' && validId(after.commentId)
        ? ['comment', after.propertyId || '', after.commentId, after.userId]
        : after.type === 'reply' && validId(after.replyId)
          ? ['reply', after.propertyId || '', after.commentId || '', after.replyId, after.userId]
          : ['notification', notificationId, after.userId];

  return { ...after, notificationId, key: hash(JSON.stringify(identity)) };
}

/**
 * Ensures zero duplicate pushes if the legacy coordinated Push Bridge cohort
 * is explicitly activated for this recipient.
 */
function shouldDeferToBridge(userId, rollout) {
  if (!rollout || rollout.mode === 'paused' || rollout.legacyIngressCoordinated !== true) {
    return false;
  }
  const cohortUsers = rollout.cohort?.userIds;
  return Array.isArray(cohortUsers) && cohortUsers.includes(userId);
}

/**
 * Builds the FCM v1 payload with complete routing metadata and Android/APNs collapse keys.
 */
function buildFcmMessage(event, token) {
  const data = {
    notificationId: String(event.notificationId).slice(0, 128),
    userId: String(event.userId).slice(0, 128),
    eventId: String(event.key).slice(0, 128),
  };
  for (const key of DATA_KEYS) {
    if (event[key] !== undefined && event[key] !== null && String(event[key]).trim() !== '') {
      data[key] = String(event[key]).slice(0, 128);
    }
  }
  const collapse =
    event.type === 'chat_message' && validId(event.chatId)
      ? hash(`chat:${event.chatId}`).slice(0, 32)
      : event.key.slice(0, 32);

  return {
    token,
    data,
    notification: {
      title: String(event.title || 'عقارات الانبار').slice(0, 120),
      body: String(event.message || event.body || '').slice(0, 500),
    },
    android: {
      priority: 'high',
      collapseKey: collapse,
      notification: {
        channelId: 'aqar_notifications',
        sound: 'default',
        tag: collapse,
      },
    },
    apns: {
      headers: {
        'apns-push-type': 'alert',
        'apns-priority': '10',
        'apns-collapse-id': collapse,
      },
      payload: {
        aps: {
          sound: 'default',
        },
      },
    },
  };
}

/**
 * Collects unique active FCM tokens from both `push_tokens` and `users/{uid}.fcmToken`,
 * deduplicated by SHA-256 hash so each device receives at most one push per event.
 */
function collectUniqueTokens(userData, tokenDocs, now = Date.now()) {
  const seen = new Map();
  const maxAgeMs = 60 * 86400000;

  for (const doc of tokenDocs || []) {
    const d = typeof doc.data === 'function' ? doc.data() : doc;
    if (!d || d.active !== true || typeof d.token !== 'string' || d.token.length < 20) continue;
    const updatedMs = timestampMillis(d.updatedAt);
    if (updatedMs > 0 && now - updatedMs > maxAgeMs) continue;
    const tokenHash = hash(d.token);
    if (!seen.has(tokenHash)) {
      seen.set(tokenHash, {
        token: d.token,
        tokenHash,
        source: 'push_tokens',
        docRef: doc.ref || null,
        updatedAt: d.updatedAt || null,
      });
    }
  }

  const legacyToken = typeof userData?.fcmToken === 'string' ? userData.fcmToken.trim() : '';
  if (legacyToken.length >= 20) {
    const tokenHash = hash(legacyToken);
    if (!seen.has(tokenHash)) {
      seen.set(tokenHash, {
        token: legacyToken,
        tokenHash,
        source: 'user_profile',
        docRef: null,
        updatedAt: null,
      });
    }
  }

  return [...seen.values()];
}

async function processAqarPushEvent(event, options = {}) {
  const db = options.db || getFirestore();
  const sendFcm =
    options.sendFcm ||
    (process.env.FUNCTIONS_EMULATOR === 'true'
      ? async (msg) => `emulator-mock:${msg.data.eventId}`
      : (msg) => getMessaging().send(msg));

  const afterSnap = event.data?.after;
  const beforeSnap = event.data?.before;
  const after = afterSnap?.exists ? afterSnap.data() : null;
  const before = beforeSnap?.exists ? beforeSnap.data() : null;
  const subjectDocId =
    typeof event.subject === 'string' && event.subject.startsWith('documents/notifications/')
      ? event.subject.slice('documents/notifications/'.length)
      : null;
  const notificationId =
    event.params?.notificationId ||
    afterSnap?.id ||
    beforeSnap?.id ||
    subjectDocId;

  const push = resolvePushEvent(after, before, notificationId);
  if (!push) return { delivered: 0, skipped: 'not_eligible' };

  const userRef = db.doc(`users/${push.userId}`);
  const settingsRef = db.doc('settings/app_settings');
  const rolloutRef = db.doc('push_bridge_config/rollout');
  const inboxRef = db.doc(`notifications/${notificationId}`);

  const [userSnap, settingsSnap, rolloutSnap, tokenSnap] = await Promise.all([
    userRef.get(),
    settingsRef.get(),
    rolloutRef.get(),
    db.collection('push_tokens').where('uid', '==', push.userId).where('active', '==', true).limit(20).get(),
  ]);

  if (!userSnap.exists) return { delivered: 0, skipped: 'user_missing' };
  const userData = userSnap.data() || {};
  if (userData.isBlocked === true || userData.notificationsEnabled === false) {
    return { delivered: 0, skipped: 'user_disabled_or_blocked' };
  }
  if (settingsSnap.data()?.allowNotifications === false) {
    return { delivered: 0, skipped: 'global_disabled' };
  }
  if (shouldDeferToBridge(push.userId, rolloutSnap.data())) {
    return { delivered: 0, skipped: 'deferred_to_bridge' };
  }

  const targets = collectUniqueTokens(userData, tokenSnap.docs);
  if (!targets.length) return { delivered: 0, skipped: 'no_tokens' };

  const results = [];
  for (const target of targets) {
    const deliveryDocId = hash(`aqar_fcm:${push.key}:${target.tokenHash}`);
    const deliveryRef = db.doc(`push_deliveries/${deliveryDocId}`);

    const claimed = await db.runTransaction(async (tx) => {
      const [claimSnap, latestUser, latestSettings, latestRollout, latestInbox] = await Promise.all([
        tx.get(deliveryRef),
        tx.get(userRef),
        tx.get(settingsRef),
        tx.get(rolloutRef),
        tx.get(inboxRef),
      ]);
      if (claimSnap.exists) return false;
      if (!latestInbox.exists || latestInbox.data()?.userId !== push.userId) return false;
      const latestReadBy = Array.isArray(latestInbox.data()?.readBy) ? latestInbox.data().readBy : [];
      if (latestReadBy.includes(push.userId)) return false;
      if (!latestUser.exists || latestUser.data()?.isBlocked === true || latestUser.data()?.notificationsEnabled === false) {
        return false;
      }
      if (latestSettings.data()?.allowNotifications === false) return false;
      if (shouldDeferToBridge(push.userId, latestRollout.data())) return false;

      if (push.type === 'chat_message') {
        if (latestInbox.data()?.unreadCount === 0) return false;
        if (validId(push.messageId)) {
          const msgSnap = await tx.get(db.doc(`chats/${push.chatId}/messages/${push.messageId}`));
          if (msgSnap.exists && (msgSnap.data()?.deletedAt || msgSnap.data()?.isRead === true || msgSnap.data()?.status === 'read')) {
            return false;
          }
        }
      }

      tx.create(deliveryRef, {
        status: 'attempting',
        pipeline: 'aqar_fcm_v1',
        uid: push.userId,
        type: String(push.type || 'general'),
        eventKey: push.key,
        notificationId: push.notificationId,
        tokenHash: target.tokenHash,
        source: target.source,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return true;
    });

    if (!claimed) {
      results.push({ tokenHash: target.tokenHash, status: 'skipped_duplicate' });
      continue;
    }

    try {
      const message = buildFcmMessage(push, target.token);
      const messageId = await sendFcm(message);
      await deliveryRef.update({
        status: 'accepted',
        providerMessageId: String(messageId || '').slice(0, 256),
        updatedAt: FieldValue.serverTimestamp(),
      });
      results.push({ tokenHash: target.tokenHash, status: 'accepted', messageId });
    } catch (error) {
      const code = String(error?.code || 'provider_unknown').slice(0, 80);
      const isInvalid = PERMANENT_ERRORS.has(code);
      await deliveryRef.update({
        status: isInvalid ? 'invalid_token' : 'review_required',
        errorCode: code,
        updatedAt: FieldValue.serverTimestamp(),
      });
      if (isInvalid) {
        if (target.docRef) {
          await target.docRef.update({ active: false, updatedAt: FieldValue.serverTimestamp() }).catch(() => {});
        } else {
          await db.runTransaction(async (tx) => {
            const uSnap = await tx.get(userRef);
            if (uSnap.exists && uSnap.data()?.fcmToken === target.token) {
              tx.update(userRef, { fcmToken: FieldValue.delete() });
            }
          }).catch(() => {});
        }
      } else {
        logger.error('aqar_fcm_delivery_failed', { deliveryDocId, code, type: push.type });
      }
      results.push({ tokenHash: target.tokenHash, status: isInvalid ? 'invalid_token' : 'review_required', code });
    }
  }

  return {
    delivered: results.filter((r) => r.status === 'accepted').length,
    results,
  };
}

exports.deliverAqarPushNotification = onDocumentWritten(
  {
    document: 'notifications/{notificationId}',
    region: 'us-central1',
    retry: true,
    maxInstances: 5,
  },
  async (event) => {
    const result = await processAqarPushEvent(event);
    logger.info('aqar_fcm_event_processed', {
      notificationId:
        event.params?.notificationId ||
        event.data?.after?.id ||
        event.data?.before?.id ||
        null,
      hasParamsId: Boolean(event.params?.notificationId),
      hasAfter: Boolean(event.data?.after?.exists),
      hasBefore: Boolean(event.data?.before?.exists),
      delivered: result.delivered || 0,
      skipped: result.skipped || null,
    });
    return result;
  },
);

Object.defineProperty(exports, '_internals', {
  value: {
    resolvePushEvent,
    shouldDeferToBridge,
    buildFcmMessage,
    collectUniqueTokens,
    processAqarPushEvent,
  },
});

