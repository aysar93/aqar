const test = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { getStorage } = require('firebase-admin/storage');
if (!['127.0.0.1:8185', 'localhost:8185'].includes(process.env.FIRESTORE_EMULATOR_HOST)) throw new Error('Local demo emulator required');
initializeApp({ projectId: 'demo-aqar', storageBucket: 'demo-aqar.appspot.com' });
const db = getFirestore();
const { deleteChatMessage, chatAwayReply, chatDeletedAttachmentCleanup, _removeAttachments } = require('./chat_functions');

test('server deletion authorizes sender, rejects expired and forged ownership, and maintains preview', async () => {
  await db.doc('users/function-owner').set({ isAdmin: false, isBlocked: false });
  await db.doc('users/function-admin').set({ isAdmin: true, isBlocked: false });
  await db.doc('settings/app_settings').set({ chatPreferences: { deleteHours: 24 } });
  const chat = db.doc('chats/function-owner');
  await chat.set({ lastMessageId: 'fresh', lastMessage: 'private' });
  const create = (id, age, senderId = 'function-owner') => chat.collection('messages').doc(id).set({ senderType: 'user', senderId, createdAt: Timestamp.fromMillis(Date.now() - age), message: 'private', type: 'text' });
  await create('fresh', 1000);
  await create('expired', 25 * 3600000);
  await create('foreign', 1000, 'other');
  const request = (messageId, uid = 'function-owner') => ({ auth: { uid }, data: { chatId: 'function-owner', messageId } });
  await assert.rejects(deleteChatMessage.run(request('expired')), error => error.code === 'permission-denied');
  await assert.rejects(deleteChatMessage.run(request('foreign')), error => error.code === 'permission-denied');
  await assert.rejects(deleteChatMessage.run(request('fresh', 'intruder')), error => error.code === 'permission-denied');
  await deleteChatMessage.run(request('fresh'));
  const deleted = (await chat.collection('messages').doc('fresh').get()).data();
  assert.equal(deleted.message, '');
  assert.equal(deleted.type, 'deleted');
  assert.equal(deleted.deletedBy, 'function-owner');
  assert.equal((await chat.get()).data().lastMessage, 'تم حذف هذه الرسالة');
  await deleteChatMessage.run(request('fresh'));
  await deleteChatMessage.run(request('expired', 'function-admin'));
});

test('outside-hours reply is server-generated and idempotent under simultaneous triggers', async () => {
  await db.doc('settings/app_settings').set({ allowChat: true, chatPreferences: { hoursEnabled: true, openingMinute: 540, closingMinute: 1080, workDays: [5], awayMessage: 'خارج وقت العمل' } });
  const chat = db.doc('chats/away-owner');
  await chat.set({ isClosed: false, isBlocked: false, unreadUser: 0, lastMessageId: 'source' });
  const reference = chat.collection('messages').doc('source');
  await reference.set({ senderType: 'user', message: 'hello', createdAt: Timestamp.fromDate(new Date('2026-10-02T20:00:00Z')) });
  const snapshot = await reference.get();
  const event = { data: snapshot, params: { chatId: 'away-owner', messageId: 'source' } };
  await Promise.all([chatAwayReply.run(event), chatAwayReply.run(event)]);
  assert.equal((await chat.collection('messages').doc('away_2026-10-02').get()).data().senderType, 'system');
  assert.equal((await chat.get()).data().unreadUser, 1);
  assert.equal((await chat.collection('messages').get()).size, 2);
});

test('deletion removes stored media and the retry trigger cleans remaining attachments', async () => {
  if (!['127.0.0.1:9198', 'localhost:9198'].includes(process.env.FIREBASE_STORAGE_EMULATOR_HOST)) throw new Error('Isolated storage emulator required');
  const bucket = getStorage().bucket();
  const audioPath = 'chat_audio/function-owner/function-owner/123.m4a';
  const imagePath = 'chat_images/function-owner/function-owner/124.jpg';
  const audio = bucket.file(audioPath);
  const image = bucket.file(imagePath);
  await audio.save(Buffer.from('audio'), { resumable: false, metadata: { contentType: 'audio/mp4' } });
  await image.save(Buffer.from('image'), { resumable: false, metadata: { contentType: 'image/jpeg' } });
  const reference = db.doc('chats/function-owner/messages/media');
  await reference.set({ senderId: 'function-owner', senderType: 'user', createdAt: Timestamp.now(), type: 'audio', message: '', audioPath, imagePath });
  await deleteChatMessage.run({ auth: { uid: 'function-owner' }, data: { chatId: 'function-owner', messageId: 'media' } });
  assert.equal((await audio.exists())[0], false);
  assert.equal((await image.exists())[0], false);
  await image.save(Buffer.from('retry cleanup'), { resumable: false });
  await chatDeletedAttachmentCleanup.run({ data: { after: await reference.get() }, params: { chatId: 'function-owner', messageId: 'media' } });
  assert.equal((await image.exists())[0], false);
});

test('server deletion updates unread counters cleanly once and preserves broker private media', async () => {
  if (!['127.0.0.1:9198', 'localhost:9198'].includes(process.env.FIREBASE_STORAGE_EMULATOR_HOST)) throw new Error('Isolated storage emulator required');
  const bucket = getStorage().bucket();
  await db.doc('users/unread-owner').set({ isAdmin: false, isBlocked: false });
  await db.doc('settings/app_settings').set({ adminUid: 'function-admin', chatPreferences: { deleteHours: 24 } });
  const chat = db.doc('chats/unread-owner');
  await chat.set({ lastMessageId: 'm2', lastMessage: 'image', unreadAdmin: 2, unreadUser: 1 });
  const privatePath = `uploads/private/chat_images/unread-owner/unread-owner/${'a'.repeat(32)}.jpg`;
  const privateFile = bucket.file(privatePath);
  await privateFile.save(Buffer.from('private-bytes'), { resumable: false, metadata: { contentType: 'image/jpeg' } });

  await chat.collection('messages').doc('m1').set({
    senderId: 'unread-owner', senderType: 'user', authorUid: 'unread-owner',
    createdAt: Timestamp.now(), type: 'text', message: 'already read', isRead: true, status: 'read',
  });
  await chat.collection('messages').doc('m2').set({
    senderId: 'unread-owner', senderType: 'user', authorUid: 'unread-owner',
    createdAt: Timestamp.now(), type: 'image', message: '', imagePath: privatePath, isRead: false, status: 'sent',
  });
  const previewRef = db.doc('notifications/chat_unread-owner_function-admin');
  await previewRef.set({
    userId: 'function-admin', chatId: 'unread-owner', type: 'chat_message',
    messageId: 'm2', message: '📷 صورة', unreadCount: 2,
  });

  // Deleting unread m2 decrements unreadAdmin and preview once, and preserves private broker media.
  await deleteChatMessage.run({ auth: { uid: 'unread-owner' }, data: { chatId: 'unread-owner', messageId: 'm2' } });
  assert.equal((await chat.get()).data().unreadAdmin, 1);
  assert.equal((await chat.get()).data().lastMessage, 'تم حذف هذه الرسالة');
  assert.equal((await previewRef.get()).data().message, 'تم حذف هذه الرسالة');
  assert.equal((await previewRef.get()).data().unreadCount, 1);
  assert.equal((await privateFile.exists())[0], true);

  // Calling deleteChatMessage again on already-deleted m2 must not double-decrement.
  await deleteChatMessage.run({ auth: { uid: 'unread-owner' }, data: { chatId: 'unread-owner', messageId: 'm2' } });
  assert.equal((await chat.get()).data().unreadAdmin, 1);
  assert.equal((await previewRef.get()).data().unreadCount, 1);

  // Deleting already-read m1 must not decrement unreadAdmin below existing unread count.
  await deleteChatMessage.run({ auth: { uid: 'unread-owner' }, data: { chatId: 'unread-owner', messageId: 'm1' } });
  assert.equal((await chat.get()).data().unreadAdmin, 1);
  assert.equal((await privateFile.exists())[0], true);
});

test('first-transition-only trigger and full live-reference check beyond limit(5)', async () => {
  if (!['127.0.0.1:9198', 'localhost:9198'].includes(process.env.FIREBASE_STORAGE_EMULATOR_HOST)) throw new Error('Isolated storage emulator required');
  const bucket = getStorage().bucket();
  const chat = db.doc('chats/ref-owner');
  await chat.set({ lastMessageId: 't0', lastMessage: 'hello' });
  const sharedPath = 'chat_images/ref-owner/ref-owner/999.jpg';
  const sharedFile = bucket.file(sharedPath);
  await sharedFile.save(Buffer.from('shared-image'), { resumable: false, metadata: { contentType: 'image/jpeg' } });

  // Seed 6 deleted tombstones carrying sharedPath plus a 7th live message referencing sharedPath.
  for (let i = 0; i < 6; i++) {
    await chat.collection('messages').doc(`t${i}`).set({
      senderId: 'ref-owner', senderType: 'user', createdAt: Timestamp.now(),
      type: 'deleted', message: '', imagePath: sharedPath, deletedAt: Timestamp.now(), deletedBy: 'ref-owner',
    });
  }
  await chat.collection('messages').doc('live7').set({
    senderId: 'ref-owner', senderType: 'user', createdAt: Timestamp.now(),
    type: 'image', message: '', imagePath: sharedPath,
  });
  await chat.collection('messages').doc('target').set({
    senderId: 'ref-owner', senderType: 'user', createdAt: Timestamp.now(),
    type: 'image', message: '', imagePath: sharedPath,
  });
  await db.doc('users/ref-owner').set({ isAdmin: false, isBlocked: false });

  await deleteChatMessage.run({ auth: { uid: 'ref-owner' }, data: { chatId: 'ref-owner', messageId: 'target' } });
  assert.equal((await sharedFile.exists())[0], true);

  // Subsequent non-first-transition write on an already-deleted message must be ignored by trigger.
  const orphanPath = 'chat_images/ref-owner/ref-owner/888.jpg';
  const orphanFile = bucket.file(orphanPath);
  await orphanFile.save(Buffer.from('orphan'), { resumable: false, metadata: { contentType: 'image/jpeg' } });
  const deletedDoc = chat.collection('messages').doc('t0');
  await chat.collection('deletionAudit').doc('t0').set({ messageId: 't0', audioPath: '', imagePath: orphanPath });
  const alreadyDeletedSnap = await deletedDoc.get();
  await chatDeletedAttachmentCleanup.run({
    data: { before: alreadyDeletedSnap, after: alreadyDeletedSnap },
    params: { chatId: 'ref-owner', messageId: 't0' },
  });
  assert.equal((await orphanFile.exists())[0], true);
});

test('generation change between metadata check and delete prevents deleting newer object (412)', async () => {
  if (!['127.0.0.1:9198', 'localhost:9198'].includes(process.env.FIREBASE_STORAGE_EMULATOR_HOST)) throw new Error('Isolated storage emulator required');
  const bucket = getStorage().bucket();
  const racePath = 'chat_images/race-owner/race-owner/777.jpg';
  const raceFile = bucket.file(racePath);
  await raceFile.save(Buffer.from('v1-old'), { resumable: false, metadata: { contentType: 'image/jpeg' } });
  const [v1Meta] = await raceFile.getMetadata();
  assert.ok(v1Meta.generation);

  const chat = db.doc('chats/race-owner');
  await chat.set({ lastMessageId: 'm1', lastMessage: 'x' });

  // Verify _removeAttachments passes ifGenerationMatch from getMetadata() and retains on 412.
  let seenPrecondition;
  let currentGen = '100';
  const raceBucket = {
    file: () => ({
      getMetadata: async () => [{ generation: '100' }],
      delete: async (opts) => {
        seenPrecondition = opts;
        currentGen = '200'; // Simulate newer generation written before delete
        if (String(opts.ifGenerationMatch) !== currentGen) {
          const err = new Error('Precondition Failed');
          err.code = 412;
          throw err;
        }
      },
    }),
  };
  const raceRes = await _removeAttachments('race-owner', [racePath], { bucket: raceBucket });
  assert.equal(seenPrecondition.ignoreNotFound, true);
  assert.equal(seenPrecondition.ifGenerationMatch, '100');
  assert.equal(raceRes.deleted, 0);
  assert.equal(raceRes.retained, true);
  assert.deepEqual(raceRes.retainedPaths, [racePath]);

  // Verify real Storage Emulator deletion succeeds with getMetadata() + ifGenerationMatch.
  const emuRes = await _removeAttachments('race-owner', [racePath]);
  assert.equal(emuRes.deleted, 1);
  assert.equal((await raceFile.exists())[0], false);
});
