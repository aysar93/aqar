const { test } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { getStorage } = require('firebase-admin/storage');

if (
  process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8185' ||
  process.env.FIREBASE_STORAGE_EMULATOR_HOST !== '127.0.0.1:9198' ||
  process.env.GCLOUD_PROJECT !== 'demo-aqar'
) {
  throw new Error('Isolated demo-aqar emulators required');
}

initializeApp({
  projectId: 'demo-aqar',
  storageBucket: 'demo-aqar.appspot.com',
});

const db = getFirestore();
const bucket = getStorage().bucket();
const externalMedia = require('./booking_external_media');
const bookingFns = require('./booking_functions');
const {
  buildBookingVenueReelId,
  syncBookingVenueReels,
} = require('./booking_venue_reels_sync');

const callExt = (name, uid, data) =>
  externalMedia[name].run({ auth: uid ? { uid, token: {} } : null, data });
const callFn = (name, uid, data) =>
  bookingFns[name].run({ auth: uid ? { uid, token: {} } : null, data });

const VALID_MP4_HEADER = Buffer.from([
  0, 0, 0, 12, 102, 116, 121, 112, 105, 115, 111, 109,
]);

function makeSnap(exists, data) {
  return {
    exists,
    data: () => (exists ? data : undefined),
  };
}

function runVenueTrigger(venueId, beforeData, afterData) {
  return syncBookingVenueReels.run({
    params: { venueId },
    data: {
      before: makeSnap(Boolean(beforeData), beforeData),
      after: makeSnap(Boolean(afterData), afterData),
    },
  });
}

async function getVenueReels(venueId) {
  const snap = await db
    .collection('booking_reels')
    .where('venueId', '==', venueId)
    .get();
  return snap.docs.map((d) => ({ id: d.id, ...d.data() }));
}

async function getActiveVenueReels(venueId) {
  const reels = await getVenueReels(venueId);
  return reels.filter((r) => r.active === true);
}

async function seedUsers(prefix) {
  const ownerUid = `${prefix}_owner`;
  const adminUid = `${prefix}_admin`;
  const nonAdminUid = `${prefix}_user`;
  await Promise.all([
    db.doc(`users/${ownerUid}`).set({ name: 'Owner', isAdmin: false, isBlocked: false }),
    db.doc(`users/${adminUid}`).set({ name: 'Admin', isAdmin: true, isBlocked: false }),
    db.doc(`users/${nonAdminUid}`).set({ name: 'User', isAdmin: false, isBlocked: false }),
  ]);
  return { ownerUid, adminUid, nonAdminUid };
}

async function seedPendingV3Video({ venueId, ownerUid, mediaId, saveFile = true, status = 'pending' }) {
  const path = `booking_media_v3/${venueId}/${ownerUid}/${mediaId}.mp4`;
  if (saveFile) {
    await bucket.file(path).save(VALID_MP4_HEADER, {
      resumable: false,
      metadata: { contentType: 'video/mp4' },
    });
  }
  await db.doc(`booking_media_reviews/${mediaId}`).set({
    schemaVersion: 3,
    kind: 'venue',
    venueId,
    ownerUid,
    ownerId: ownerUid,
    provider: 'firebase',
    path,
    type: 'video/mp4',
    status,
  });
  return path;
}

async function cleanupFixture({ users = [], venueIds = [], mediaIds = [], storagePaths = [] }) {
  const ops = [];
  for (const uid of users) ops.push(db.doc(`users/${uid}`).delete().catch(() => {}));
  for (const vid of venueIds) {
    ops.push(db.doc(`booking_venues/${vid}`).delete().catch(() => {}));
    ops.push(db.doc(`booking_ownership_proofs/${vid}`).delete().catch(() => {}));
    const reels = await db.collection('booking_reels').where('venueId', '==', vid).get().catch(() => null);
    if (reels) {
      for (const d of reels.docs) ops.push(d.ref.delete().catch(() => {}));
    }
  }
  for (const mid of mediaIds) ops.push(db.doc(`booking_media_reviews/${mid}`).delete().catch(() => {}));
  for (const p of storagePaths) ops.push(bucket.file(p).delete({ ignoreNotFound: true }).catch(() => {}));
  await Promise.all(ops);
}

test('P0: approveBookingVenue with pending ownership proof and video succeeds without Read-After-Write error', async () => {
  const prefix = `p10_p0_${Date.now()}`;
  const { ownerUid, adminUid } = await seedUsers(prefix);
  const venueId = `${prefix}_v`;
  const mediaId = `${prefix}_m1`;
  const storagePaths = [];
  try {
    await db.doc(`booking_venues/${venueId}`).set({
      ownerId: ownerUid,
      name: 'مزرعة النخيل',
      description: 'مزرعة فاخرة',
      category: 'farm',
      location: 'الرمادي',
      price: 150000,
      deposit: 50000,
      active: false,
      verificationStatus: 'pending',
      mediaPaths: [],
    });
    await db.doc(`booking_ownership_proofs/${venueId}`).set({
      venueId,
      ownerId: ownerUid,
      path: `booking_ownership_documents/${venueId}/${ownerUid}/proof.jpg`,
      status: 'pending',
    });
    const vidPath = await seedPendingV3Video({ venueId, ownerUid, mediaId });
    storagePaths.push(vidPath);

    await callFn('approveBookingVenue', adminUid, {
      venueId,
      publish: true,
      approvePendingMedia: true,
    });

    const proofAfter = (await db.doc(`booking_ownership_proofs/${venueId}`).get()).data();
    assert.equal(proofAfter.status, 'verified', 'Pending ownership proof must be verified');

    const venueAfter = (await db.doc(`booking_venues/${venueId}`).get()).data();
    assert.equal(venueAfter.active, true);
    assert.equal(venueAfter.verificationStatus, 'verified');
    assert.ok(venueAfter.mediaPaths.includes(vidPath));

    const reels = await getActiveVenueReels(venueId);
    assert.equal(reels.length, 1, 'Initial approval with pending proof + video must create 1 active Reel');
    assert.equal(reels[0].id, buildBookingVenueReelId(venueId, vidPath));
    assert.equal(reels[0].videoUrl, vidPath);
    assert.equal(reels[0].ownerId, ownerUid);
  } finally {
    await cleanupFixture({
      users: [ownerUid, adminUid],
      venueIds: [venueId],
      mediaIds: [mediaId],
      storagePaths,
    });
  }
});

test('Initial approval of venue without video creates 0 Reels', async () => {
  const prefix = `p10_novid_${Date.now()}`;
  const { ownerUid, adminUid } = await seedUsers(prefix);
  const venueId = `${prefix}_v`;
  try {
    await db.doc(`booking_venues/${venueId}`).set({
      ownerId: ownerUid,
      name: 'شاليه بدون فيديو',
      category: 'chalet',
      location: 'الفلوجة',
      price: 100000,
      active: false,
      verificationStatus: 'pending',
      mediaPaths: [`booking_media_v3/${venueId}/${ownerUid}/photo1.jpg`],
    });
    await callFn('approveBookingVenue', adminUid, {
      venueId,
      publish: true,
      approvePendingMedia: false,
    });
    assert.equal((await getVenueReels(venueId)).length, 0);
  } finally {
    await cleanupFixture({ users: [ownerUid, adminUid], venueIds: [venueId] });
  }
});

test('Approved venue edit adding 1 or 2 videos, re-approval idempotency, and concurrent Trigger execution', async () => {
  const prefix = `p10_edit_${Date.now()}`;
  const { ownerUid, adminUid } = await seedUsers(prefix);
  const venueId = `${prefix}_v`;
  const mediaIds = [`${prefix}_m1`, `${prefix}_m2`, `${prefix}_m3`];
  const storagePaths = [];
  try {
    await db.doc(`booking_venues/${venueId}`).set({
      ownerId: ownerUid,
      name: 'شاليه الفرات',
      category: 'chalet',
      location: 'الرمادي',
      price: 120000,
      active: true,
      verificationStatus: 'verified',
      mediaPaths: [],
    });

    // Pending video MUST NOT appear before approval
    const vid1 = await seedPendingV3Video({ venueId, ownerUid, mediaId: mediaIds[0] });
    storagePaths.push(vid1);
    assert.equal((await getVenueReels(venueId)).length, 0);

    await callExt('reviewBookingExternalMedia', adminUid, {
      mediaId: mediaIds[0],
      approved: true,
    });
    assert.equal((await getActiveVenueReels(venueId)).length, 1);

    // Add 2 more videos and approve both -> 3 distinct reels
    const vid2 = await seedPendingV3Video({ venueId, ownerUid, mediaId: mediaIds[1] });
    const vid3 = await seedPendingV3Video({ venueId, ownerUid, mediaId: mediaIds[2] });
    storagePaths.push(vid2, vid3);
    await callExt('reviewBookingExternalMedia', adminUid, { mediaId: mediaIds[1], approved: true });
    await callExt('reviewBookingExternalMedia', adminUid, { mediaId: mediaIds[2], approved: true });
    assert.equal((await getActiveVenueReels(venueId)).length, 3);

    // Re-approval must NOT duplicate
    await callFn('approveBookingVenue', adminUid, {
      venueId,
      publish: true,
      overrideReason: 'idempotency check',
    });
    assert.equal((await getActiveVenueReels(venueId)).length, 3);

    // Concurrent double execution of exported Trigger syncBookingVenueReels
    const currentVenue = (await db.doc(`booking_venues/${venueId}`).get()).data();
    await Promise.all([
      runVenueTrigger(venueId, { ...currentVenue, name: 'شاليه الفرات القديم' }, currentVenue),
      runVenueTrigger(venueId, { ...currentVenue, name: 'شاليه الفرات القديم' }, currentVenue),
    ]);
    assert.equal((await getActiveVenueReels(venueId)).length, 3);
  } finally {
    await cleanupFixture({
      users: [ownerUid, adminUid],
      venueIds: [venueId],
      mediaIds,
      storagePaths,
    });
  }
});

test('P2: Exported Trigger preserves all counters & createdAt on metadata edit and skips unrelated bookingRevision writes', async () => {
  const prefix = `p10_p2_${Date.now()}`;
  const { ownerUid, adminUid } = await seedUsers(prefix);
  const venueId = `${prefix}_v`;
  const mediaId = `${prefix}_m1`;
  const storagePaths = [];
  try {
    const vidPath = await seedPendingV3Video({ venueId, ownerUid, mediaId });
    storagePaths.push(vidPath);
    await db.doc(`booking_venues/${venueId}`).set({
      ownerId: ownerUid,
      name: 'قاعة الأنبار',
      category: 'hall',
      location: 'الرمادي',
      price: 500000,
      active: true,
      verificationStatus: 'verified',
      bookingRevision: 1,
      mediaPaths: [],
    });

    await callExt('reviewBookingExternalMedia', adminUid, { mediaId, approved: true });
    const reelId = buildBookingVenueReelId(venueId, vidPath);
    const fixedCreatedAt = Timestamp.fromMillis(1700000000000);
    await db.doc(`booking_reels/${reelId}`).update({
      likesCount: 42,
      commentsCount: 11,
      sharesCount: 7,
      viewsCount: 320,
      createdAt: fixedCreatedAt,
    });

    // Unrelated change (bookingRevision only) -> Trigger skips without touching reels
    const beforeData = (await db.doc(`booking_venues/${venueId}`).get()).data();
    const afterRevisionOnly = { ...beforeData, bookingRevision: 2 };
    const skipRes = await runVenueTrigger(venueId, beforeData, afterRevisionOnly);
    assert.equal(skipRes.skipped, true);
    assert.equal(skipRes.reason, 'no_relevant_change');

    // Metadata change (name & price) -> Trigger updates metadata & preserves ALL counters + createdAt
    await db.doc(`booking_venues/${venueId}`).update({ name: 'قاعة الأنبار الكبرى', price: 550000 });
    const afterMetaData = (await db.doc(`booking_venues/${venueId}`).get()).data();
    await runVenueTrigger(venueId, beforeData, afterMetaData);

    const reelAfter = (await db.doc(`booking_reels/${reelId}`).get()).data();
    assert.equal(reelAfter.venueName, 'قاعة الأنبار الكبرى');
    assert.equal(reelAfter.price, 550000);
    assert.equal(reelAfter.likesCount, 42);
    assert.equal(reelAfter.commentsCount, 11);
    assert.equal(reelAfter.sharesCount, 7);
    assert.equal(reelAfter.viewsCount, 320);
    assert.equal(reelAfter.createdAt.toMillis(), fixedCreatedAt.toMillis());
  } finally {
    await cleanupFixture({
      users: [ownerUid, adminUid],
      venueIds: [venueId],
      mediaIds: [mediaId],
      storagePaths,
    });
  }
});

test('P1: Video deletion, venue deactivation/rejection deactivate Reels (active:false) preserving history, and reactivation restores same doc', async () => {
  const prefix = `p10_p1_${Date.now()}`;
  const { ownerUid, adminUid } = await seedUsers(prefix);
  const venueId = `${prefix}_v`;
  const mediaId = `${prefix}_m1`;
  const storagePaths = [];
  try {
    const vidPath = await seedPendingV3Video({ venueId, ownerUid, mediaId });
    storagePaths.push(vidPath);
    await db.doc(`booking_venues/${venueId}`).set({
      ownerId: ownerUid,
      name: 'مزرعة السلام',
      category: 'farm',
      location: 'هيت',
      price: 180000,
      active: true,
      verificationStatus: 'verified',
      mediaPaths: [],
    });

    await callExt('reviewBookingExternalMedia', adminUid, { mediaId, approved: true });
    const reelId = buildBookingVenueReelId(venueId, vidPath);
    const fixedCreatedAt = Timestamp.fromMillis(1710000000000);
    await db.doc(`booking_reels/${reelId}`).update({
      likesCount: 15,
      commentsCount: 4,
      sharesCount: 2,
      viewsCount: 99,
      createdAt: fixedCreatedAt,
    });

    // 1) Deactivate venue -> Trigger sets active: false, keeps doc & counters
    const vBeforeDeactivate = (await db.doc(`booking_venues/${venueId}`).get()).data();
    await callFn('setBookingVenueActive', adminUid, { venueId, active: false, reason: 'صيانة' });
    const vAfterDeactivate = (await db.doc(`booking_venues/${venueId}`).get()).data();
    await runVenueTrigger(venueId, vBeforeDeactivate, vAfterDeactivate);

    let reelSnap = await db.doc(`booking_reels/${reelId}`).get();
    assert.equal(reelSnap.exists, true, 'Historical reel must not be deleted');
    assert.equal(reelSnap.data().active, false, 'Deactivated venue reel must be active:false');
    assert.equal(reelSnap.data().likesCount, 15);
    assert.equal(reelSnap.data().createdAt.toMillis(), fixedCreatedAt.toMillis());
    assert.equal((await getActiveVenueReels(venueId)).length, 0);

    // 2) Reactivate venue -> Trigger restores active: true on SAME doc, 0 duplicates
    await callFn('setBookingVenueActive', adminUid, { venueId, active: true, reason: 'عودة للعمل' });
    const vAfterReactivate = (await db.doc(`booking_venues/${venueId}`).get()).data();
    await runVenueTrigger(venueId, vAfterDeactivate, vAfterReactivate);

    reelSnap = await db.doc(`booking_reels/${reelId}`).get();
    assert.equal(reelSnap.data().active, true, 'Reactivated venue reel must become active:true');
    assert.equal(reelSnap.data().likesCount, 15);
    assert.equal(reelSnap.data().commentsCount, 4);
    assert.equal(reelSnap.data().sharesCount, 2);
    assert.equal(reelSnap.data().viewsCount, 99);
    assert.equal(reelSnap.data().createdAt.toMillis(), fixedCreatedAt.toMillis());
    assert.equal((await getVenueReels(venueId)).length, 1);

    // 3) Delete video via removeBookingExternalMedia -> immediately sets active: false
    await callExt('removeBookingExternalMedia', ownerUid, { venueId, path: vidPath });
    reelSnap = await db.doc(`booking_reels/${reelId}`).get();
    assert.equal(reelSnap.exists, true, 'Historical reel preserved after video removal');
    assert.equal(reelSnap.data().active, false, 'Removed video reel must be active:false immediately');
    assert.equal(reelSnap.data().deactivatedReason, 'media_removed');
    assert.equal((await getActiveVenueReels(venueId)).length, 0);

    // 4) Reject venue -> Trigger ensures reels remain inactive
    const vBeforeReject = (await db.doc(`booking_venues/${venueId}`).get()).data();
    await callFn('rejectBookingVenue', adminUid, { venueId, reason: 'مخالفة' });
    const vAfterReject = (await db.doc(`booking_venues/${venueId}`).get()).data();
    await runVenueTrigger(venueId, vBeforeReject, vAfterReject);
    assert.equal((await getActiveVenueReels(venueId)).length, 0);
  } finally {
    await cleanupFixture({
      users: [ownerUid, adminUid],
      venueIds: [venueId],
      mediaIds: [mediaId],
      storagePaths,
    });
  }
});

test('Security & invalid states: rejected, uploading, missing Storage file, and non-admin approval create 0 Reels', async () => {
  const prefix = `p10_sec_${Date.now()}`;
  const { ownerUid, adminUid, nonAdminUid } = await seedUsers(prefix);
  const venueId = `${prefix}_v`;
  const mediaIds = [`${prefix}_rej`, `${prefix}_upl`, `${prefix}_missing`, `${prefix}_nonadmin`];
  const storagePaths = [];
  try {
    await db.doc(`booking_venues/${venueId}`).set({
      ownerId: ownerUid,
      name: 'شاليه الحماية',
      category: 'chalet',
      location: 'الرمادي',
      price: 100000,
      active: true,
      verificationStatus: 'verified',
      mediaPaths: [],
    });

    // Rejected edit
    const rejPath = await seedPendingV3Video({ venueId, ownerUid, mediaId: mediaIds[0] });
    storagePaths.push(rejPath);
    await callExt('reviewBookingExternalMedia', adminUid, {
      mediaId: mediaIds[0],
      approved: false,
      reason: 'غير مطابق',
    });

    // Incomplete uploading status
    const uplPath = await seedPendingV3Video({
      venueId,
      ownerUid,
      mediaId: mediaIds[1],
      status: 'uploading',
    });
    storagePaths.push(uplPath);
    await assert.rejects(
      callExt('reviewBookingExternalMedia', adminUid, { mediaId: mediaIds[1], approved: true })
    );

    // Missing Storage file
    await seedPendingV3Video({
      venueId,
      ownerUid,
      mediaId: mediaIds[2],
      saveFile: false,
    });
    await assert.rejects(
      callExt('reviewBookingExternalMedia', adminUid, { mediaId: mediaIds[2], approved: true })
    );

    // Non-admin approval attempt
    const nonAdminPath = await seedPendingV3Video({ venueId, ownerUid, mediaId: mediaIds[3] });
    storagePaths.push(nonAdminPath);
    await assert.rejects(
      callExt('reviewBookingExternalMedia', nonAdminUid, { mediaId: mediaIds[3], approved: true }),
      (err) => err.code === 'permission-denied'
    );

    assert.equal((await getVenueReels(venueId)).length, 0);
  } finally {
    await cleanupFixture({
      users: [ownerUid, adminUid, nonAdminUid],
      venueIds: [venueId],
      mediaIds,
      storagePaths,
    });
  }
});
