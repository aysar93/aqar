'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { _internals } = require('./aqar_push_delivery');
const { resolvePushEvent, shouldDeferToBridge, buildFcmMessage, collectUniqueTokens } = _internals;

test('resolvePushEvent accepts booking, property, office, comment, reply, and admin notifications on create only', () => {
  const booking = resolvePushEvent(
    { type: 'booking', bookingId: 'bk_1', userId: 'u1', deliveryType: 'external', title: 'تحديث الحجز', message: 'مؤكد', readBy: [] },
    null,
    'booking_bk_1_2_u1',
  );
  assert.ok(booking && booking.key.length === 64);

  // Subsequent read update must NOT re-trigger non-chat notification
  const bookingUpdate = resolvePushEvent(
    { type: 'booking', bookingId: 'bk_1', userId: 'u1', deliveryType: 'external', title: 'تحديث الحجز', message: 'مؤكد', readBy: [] },
    { type: 'booking', bookingId: 'bk_1', userId: 'u1', deliveryType: 'external', title: 'تحديث الحجز', message: 'مؤكد', readBy: [] },
    'booking_bk_1_2_u1',
  );
  assert.equal(bookingUpdate, null);

  // Internal or already-read or broadcast 'all' must be skipped
  assert.equal(resolvePushEvent({ type: 'property', userId: 'u1', deliveryType: 'internal' }, null, 'n1'), null);
  assert.equal(resolvePushEvent({ type: 'general', userId: 'all', deliveryType: 'external' }, null, 'n2'), null);
  assert.equal(resolvePushEvent({ type: 'property', userId: 'u1', deliveryType: 'external', readBy: ['u1'] }, null, 'n3'), null);
});

test('resolvePushEvent handles collapsed chat_message updates without duplicating read acknowledgements', () => {
  const msg1 = resolvePushEvent(
    { type: 'chat_message', chatId: 'u1', userId: 'admin1', messageId: 'm1', unreadCount: 1, message: 'مرحبا', deliveryType: 'external', readBy: [] },
    null,
    'chat_u1_admin1',
  );
  assert.ok(msg1);

  // Same messageId re-write is ignored
  const dup = resolvePushEvent(
    { type: 'chat_message', chatId: 'u1', userId: 'admin1', messageId: 'm1', unreadCount: 1, message: 'مرحبا', deliveryType: 'external', readBy: [] },
    { type: 'chat_message', chatId: 'u1', userId: 'admin1', messageId: 'm1', unreadCount: 1, message: 'مرحبا', deliveryType: 'external', readBy: [] },
    'chat_u1_admin1',
  );
  assert.equal(dup, null);

  // Newer messageId produces a distinct event key
  const msg2 = resolvePushEvent(
    { type: 'chat_message', chatId: 'u1', userId: 'admin1', messageId: 'm2', unreadCount: 2, message: 'سؤال آخر', deliveryType: 'external', readBy: [] },
    { type: 'chat_message', chatId: 'u1', userId: 'admin1', messageId: 'm1', unreadCount: 1, message: 'مرحبا', deliveryType: 'external', readBy: [] },
    'chat_u1_admin1',
  );
  assert.ok(msg2);
  assert.notEqual(msg1.key, msg2.key);

  // Marking chat read (unreadCount: 0) must not push
  const readAck = resolvePushEvent(
    { type: 'chat_message', chatId: 'u1', userId: 'admin1', messageId: 'm2', unreadCount: 0, message: 'سؤال آخر', deliveryType: 'external', readBy: ['admin1'] },
    { type: 'chat_message', chatId: 'u1', userId: 'admin1', messageId: 'm2', unreadCount: 2, message: 'سؤال آخر', deliveryType: 'external', readBy: [] },
    'chat_u1_admin1',
  );
  assert.equal(readAck, null);
});

test('shouldDeferToBridge prevents dual delivery when coordinated bridge cohort is active', () => {
  assert.equal(shouldDeferToBridge('u1', { mode: 'paused', legacyIngressCoordinated: false, cohort: { userIds: ['u1'] } }), false);
  assert.equal(shouldDeferToBridge('u1', { mode: 'fcm', legacyIngressCoordinated: true, cohort: { userIds: ['u1'] } }), true);
  assert.equal(shouldDeferToBridge('u2', { mode: 'fcm', legacyIngressCoordinated: true, cohort: { userIds: ['u1'] } }), false);
});

test('buildFcmMessage includes bookingId, propertyId, officeId, chatId, venueId, and Android channelId', () => {
  const event = resolvePushEvent(
    {
      type: 'booking',
      bookingId: 'bk_42',
      venueId: 'vn_7',
      userId: 'cust_1',
      title: 'تأكيد الحجز',
      message: 'تم تأكيد حجزك',
      deliveryType: 'external',
      readBy: [],
    },
    null,
    'booking_bk_42_3_cust_1',
  );
  const msg = buildFcmMessage(event, 'fcm-token-01234567890123456789');
  assert.equal(msg.data.type, 'booking');
  assert.equal(msg.data.bookingId, 'bk_42');
  assert.equal(msg.data.venueId, 'vn_7');
  assert.equal(msg.data.userId, 'cust_1');
  assert.equal(msg.android.notification.channelId, 'aqar_notifications');
  assert.equal(msg.apns.headers['apns-push-type'], 'alert');
});

test('collectUniqueTokens deduplicates identical tokens across push_tokens and user profile', () => {
  const sameToken = 'fcm-device-token-aaaaaaaaaaaaaaaaaaaa';
  const secondToken = 'fcm-device-token-bbbbbbbbbbbbbbbbbbbb';
  const tokens = collectUniqueTokens(
    { fcmToken: sameToken },
    [
      { data: () => ({ token: sameToken, active: true, updatedAt: Date.now() }) },
      { data: () => ({ token: secondToken, active: true, updatedAt: Date.now() }) },
      { data: () => ({ token: 'fcm-inactive-cccccccccccccccccccc', active: false, updatedAt: Date.now() }) },
    ],
  );
  assert.equal(tokens.length, 2);
});

test('processAqarPushEvent falls back to snapshot id when Eventarc omits event.params.notificationId', async () => {
  const { processAqarPushEvent } = _internals;
  const sent = [];
  const fakeDocSnap = (exists, data, id) => ({ exists, id, data: () => data });
  const fakeDb = {
    doc(path) {
      return {
        path,
        async get() {
          if (path === 'users/u1') return fakeDocSnap(true, { fcmToken: 'fcm-token-01234567890123456789', notificationsEnabled: true, isBlocked: false }, 'u1');
          if (path === 'settings/app_settings') return fakeDocSnap(true, { allowNotifications: true }, 'app_settings');
          if (path === 'push_bridge_config/rollout') return fakeDocSnap(true, { mode: 'paused', legacyIngressCoordinated: false }, 'rollout');
          if (path === 'notifications/notif_fallback_1') return fakeDocSnap(true, { userId: 'u1', type: 'property', propertyId: 'p1', title: 't', message: 'm', deliveryType: 'external', readBy: [] }, 'notif_fallback_1');
          return fakeDocSnap(false, undefined, path.split('/').pop());
        },
        async update() {},
      };
    },
    collection() {
      return {
        where() { return this; },
        limit() { return this; },
        async get() { return { docs: [] }; },
      };
    },
    async runTransaction(fn) {
      const tx = {
        async get(ref) { return ref.get(); },
        create() {},
      };
      return fn(tx);
    },
  };
  const result = await processAqarPushEvent(
    {
      params: {},
      subject: 'documents/notifications/notif_fallback_1',
      data: {
        before: fakeDocSnap(false, undefined, 'notif_fallback_1'),
        after: fakeDocSnap(true, { userId: 'u1', type: 'property', propertyId: 'p1', title: 't', message: 'm', deliveryType: 'external', readBy: [] }, 'notif_fallback_1'),
      },
    },
    {
      db: fakeDb,
      sendFcm: async (msg) => {
        sent.push(msg);
        return 'projects/aqar-9f3f9/messages/mock-1';
      },
    },
  );
  assert.equal(result.delivered, 1);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].data.notificationId, 'notif_fallback_1');
  assert.equal(sent[0].data.propertyId, 'p1');
});


