'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');

if (!getApps().length) {
  initializeApp({ projectId: process.env.GCLOUD_PROJECT || 'aqar-9f3f9' });
}

const db = getFirestore();
const { _internals } = require('./aqar_push_delivery');
const { processAqarPushEvent } = _internals;

function snap(exists, data) {
  return { exists, data: () => data };
}

test('deliverAqarPushNotification delivers once per token across roles, deduplicates retries, and honors blocks/preferences/bridge', async () => {
  const sent = [];
  const mockSend = async (msg) => {
    sent.push(msg);
    return `fcm-ok-${sent.length}`;
  };

  await db.doc('settings/app_settings').set({ allowNotifications: true }, { merge: true });
  await db.doc('push_bridge_config/rollout').set({
    mode: 'paused',
    legacyIngressCoordinated: false,
    cohort: { userIds: [], providers: ['fcm'], installations: [], legacyTargets: [] },
  });

  // 1. Booking notification to venue owner / customer -> delivers once, retry is deduplicated
  const token1 = 'fcm-live-token-owner-000000000000000001';
  await db.doc('users/push_u1').set({ isBlocked: false, notificationsEnabled: true, fcmToken: token1 });
  const bkNotif = {
    notificationId: 'booking_bk100_1_push_u1',
    type: 'booking',
    bookingId: 'bk100',
    userId: 'push_u1',
    title: 'تحديث الحجز',
    message: 'تم تأكيد الحجز',
    deliveryType: 'external',
    readBy: [],
  };
  await db.doc(`notifications/${bkNotif.notificationId}`).set(bkNotif);

  const r1 = await processAqarPushEvent(
    { params: { notificationId: bkNotif.notificationId }, data: { before: snap(false, null), after: snap(true, bkNotif) } },
    { db, sendFcm: mockSend },
  );
  assert.equal(r1.delivered, 1);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].data.bookingId, 'bk100');
  assert.equal(sent[0].android.notification.channelId, 'aqar_notifications');

  // Exact retry MUST be deduplicated (0 additional sends)
  const r1Retry = await processAqarPushEvent(
    { params: { notificationId: bkNotif.notificationId }, data: { before: snap(false, null), after: snap(true, bkNotif) } },
    { db, sendFcm: mockSend },
  );
  assert.equal(r1Retry.delivered, 0);
  assert.equal(sent.length, 1);

  // 2. Office subscription notification to office owner
  const tokenOffice = 'fcm-live-token-office-0000000000000002';
  await db.doc('users/push_office_owner').set({ isBlocked: false, notificationsEnabled: true, fcmToken: tokenOffice });
  const offNotif = {
    notificationId: 'office_sub_sub1_approve',
    type: 'office_notification',
    officeId: 'off_55',
    subscriptionId: 'sub1',
    userId: 'push_office_owner',
    title: 'تم تفعيل اشتراك المكتب',
    message: 'تم تفعيل الباقة بنجاح',
    deliveryType: 'external',
    readBy: [],
  };
  await db.doc(`notifications/${offNotif.notificationId}`).set(offNotif);
  const rOffice = await processAqarPushEvent(
    { params: { notificationId: offNotif.notificationId }, data: { before: snap(false, null), after: snap(true, offNotif) } },
    { db, sendFcm: mockSend },
  );
  assert.equal(rOffice.delivered, 1);
  assert.equal(sent[1].data.officeId, 'off_55');

  // 3. Collapsed chat message to admin (msg1 then msg2, then read ack ignored)
  const tokenAdmin = 'fcm-live-token-admin-00000000000000003';
  await db.doc('users/push_admin').set({ isAdmin: true, isBlocked: false, notificationsEnabled: true, fcmToken: tokenAdmin });
  const chat1 = {
    notificationId: 'chat_push_u1_push_admin',
    type: 'chat_message',
    chatId: 'push_u1',
    messageId: 'cmsg_1',
    unreadCount: 1,
    userId: 'push_admin',
    title: 'رسالة جديدة',
    message: 'السلام عليكم',
    deliveryType: 'external',
    readBy: [],
  };
  await db.doc(`notifications/${chat1.notificationId}`).set(chat1);
  const rChat1 = await processAqarPushEvent(
    { params: { notificationId: chat1.notificationId }, data: { before: snap(false, null), after: snap(true, chat1) } },
    { db, sendFcm: mockSend },
  );
  assert.equal(rChat1.delivered, 1);

  const chat2 = { ...chat1, messageId: 'cmsg_2', unreadCount: 2, message: 'كم السعر؟' };
  await db.doc(`notifications/${chat2.notificationId}`).set(chat2);
  const rChat2 = await processAqarPushEvent(
    { params: { notificationId: chat2.notificationId }, data: { before: snap(true, chat1), after: snap(true, chat2) } },
    { db, sendFcm: mockSend },
  );
  assert.equal(rChat2.delivered, 1);

  const chatRead = { ...chat2, unreadCount: 0, readBy: ['push_admin'] };
  await db.doc(`notifications/${chatRead.notificationId}`).set(chatRead);
  const rChatRead = await processAqarPushEvent(
    { params: { notificationId: chatRead.notificationId }, data: { before: snap(true, chat2), after: snap(true, chatRead) } },
    { db, sendFcm: mockSend },
  );
  assert.equal(rChatRead.delivered, 0);

  // 4. Blocked user and disabled notifications receive 0 pushes
  await db.doc('users/push_blocked').set({ isBlocked: true, notificationsEnabled: true, fcmToken: 'fcm-blocked-token-0000000000000004' });
  const blkNotif = { notificationId: 'n_blk_1', type: 'property_approved', propertyId: 'p1', userId: 'push_blocked', deliveryType: 'external', readBy: [] };
  await db.doc('notifications/n_blk_1').set(blkNotif);
  const rBlk = await processAqarPushEvent(
    { params: { notificationId: 'n_blk_1' }, data: { before: snap(false, null), after: snap(true, blkNotif) } },
    { db, sendFcm: mockSend },
  );
  assert.equal(rBlk.delivered, 0);

  // 5. Invalid FCM token gets automatically cleaned up from user profile
  const badToken = 'fcm-dead-token-000000000000000000005';
  await db.doc('users/push_dead').set({ isBlocked: false, notificationsEnabled: true, fcmToken: badToken });
  const deadNotif = { notificationId: 'n_dead_1', type: 'property_approved', propertyId: 'p2', userId: 'push_dead', deliveryType: 'external', readBy: [] };
  await db.doc('notifications/n_dead_1').set(deadNotif);
  const rDead = await processAqarPushEvent(
    { params: { notificationId: 'n_dead_1' }, data: { before: snap(false, null), after: snap(true, deadNotif) } },
    {
      db,
      sendFcm: async () => {
        const err = new Error('not registered');
        err.code = 'messaging/registration-token-not-registered';
        throw err;
      },
    },
  );
  assert.equal(rDead.delivered, 0);
  const updatedDead = (await db.doc('users/push_dead').get()).data();
  assert.equal(updatedDead.fcmToken, undefined);

  // 6. Active coordinated bridge cohort defers cleanly (zero duplicate push)
  await db.doc('push_bridge_config/rollout').set({
    mode: 'fcm',
    legacyIngressCoordinated: true,
    cohort: { userIds: ['push_u1'], providers: ['fcm'], installations: [], legacyTargets: [] },
  });
  const deferNotif = { notificationId: 'n_defer_1', type: 'property_approved', propertyId: 'p3', userId: 'push_u1', deliveryType: 'external', readBy: [] };
  await db.doc('notifications/n_defer_1').set(deferNotif);
  const rDefer = await processAqarPushEvent(
    { params: { notificationId: 'n_defer_1' }, data: { before: snap(false, null), after: snap(true, deferNotif) } },
    { db, sendFcm: mockSend },
  );
  assert.equal(rDefer.delivered, 0);
  assert.equal(rDefer.skipped, 'deferred_to_bridge');
});

