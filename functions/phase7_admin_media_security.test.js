const { test } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getStorage } = require('firebase-admin/storage');

if (
  process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8185' ||
  process.env.GCLOUD_PROJECT !== 'demo-aqar'
) {
  throw new Error('Isolated demo-aqar emulator required');
}

initializeApp({
  projectId: 'demo-aqar',
  storageBucket: 'demo-aqar.appspot.com',
});

const db = getFirestore();
const externalMedia = require('./booking_external_media');
const bookingFns = require('./booking_functions');

const callExt = (name, uid, data) =>
  externalMedia[name].run({ auth: uid ? { uid, token: {} } : null, data });
const callFn = (name, uid, data) =>
  bookingFns[name].run({ auth: uid ? { uid, token: {} } : null, data });

test('Phase 7: Pre-Auth Oracle closed + Option A SoD + Schema v1/v3 across all 4 admin review callables', async (t) => {
  const prefix = `p7_${Date.now()}`;
  const ownerUid = `${prefix}_owner`;
  const regularUid = `${prefix}_regular`;
  const adminIndepUid = `${prefix}_admin_indep`;
  const adminOwnerUid = `${prefix}_admin_owner`;

  await db.doc(`users/${ownerUid}`).set({ name: 'Owner', isAdmin: false, isBlocked: false });
  await db.doc(`users/${regularUid}`).set({ name: 'User', isAdmin: false, isBlocked: false });
  await db.doc(`users/${adminIndepUid}`).set({ name: 'Admin B', isAdmin: true, isBlocked: false });
  await db.doc(`users/${adminOwnerUid}`).set({ name: 'Admin Owner', isAdmin: true, isBlocked: false });

  const ownerVenueId = `${prefix}_venue_owner`;
  const adminVenueId = `${prefix}_venue_admin`;
  await db.doc(`booking_venues/${ownerVenueId}`).set({
    ownerId: ownerUid,
    name: 'مزرعة المالك',
    active: false,
    verificationStatus: 'pending',
    mediaPaths: [],
  });
  await db.doc(`booking_venues/${adminVenueId}`).set({
    ownerId: adminOwnerUid,
    name: 'مزرعة المدير المالك',
    active: false,
    verificationStatus: 'pending',
    mediaPaths: [],
  });

  // Seed v3 media (owner's venue & admin-owned venue)
  const v3OwnerId = `${prefix}_v3_owner`;
  const v3OwnerPath = `booking_media_v3/${ownerVenueId}/${ownerUid}/${v3OwnerId}.jpg`;
  const v3AdminId = `${prefix}_v3_admin`;
  const v3AdminPath = `booking_media_v3/${adminVenueId}/${adminOwnerUid}/${v3AdminId}.jpg`;

  // Seed v1 media (owner's venue & admin-owned venue)
  const v1OwnerId = `${ownerVenueId}_p1.jpg`;
  const v1OwnerPath = `booking_media/${ownerVenueId}/${ownerUid}/p1.jpg`;
  const v1AdminId = `${adminVenueId}_p2.jpg`;
  const v1AdminPath = `booking_media/${adminVenueId}/${adminOwnerUid}/p2.jpg`;

  // Seed ownership proofs
  await db.doc(`booking_ownership_proofs/${ownerVenueId}`).set({
    venueId: ownerVenueId,
    ownerId: ownerUid,
    status: 'pending',
  });
  await db.doc(`booking_ownership_proofs/${adminVenueId}`).set({
    venueId: adminVenueId,
    ownerId: adminOwnerUid,
    status: 'pending',
  });

  const bucket = getStorage().bucket();
  for (const p of [v3OwnerPath, v3AdminPath, v1OwnerPath, v1AdminPath]) {
    await bucket.file(p).save(Buffer.from('jpeg-fixture'), {
      resumable: false,
      metadata: { contentType: 'image/jpeg' },
    });
  }

  await db.doc(`booking_media_reviews/${v3OwnerId}`).set({
    schemaVersion: 3,
    kind: 'venue',
    venueId: ownerVenueId,
    ownerUid,
    ownerId: ownerUid,
    provider: 'firebase',
    path: v3OwnerPath,
    type: 'image/jpeg',
    status: 'pending',
  });
  await db.doc(`booking_media_reviews/${v3AdminId}`).set({
    schemaVersion: 3,
    kind: 'venue',
    venueId: adminVenueId,
    ownerUid: adminOwnerUid,
    ownerId: adminOwnerUid,
    provider: 'firebase',
    path: v3AdminPath,
    type: 'image/jpeg',
    status: 'pending',
  });
  await db.doc(`booking_media_reviews/${v1OwnerId}`).set({
    venueId: ownerVenueId,
    ownerId: ownerUid,
    path: v1OwnerPath,
    type: 'image/jpeg',
    status: 'pending',
  });
  await db.doc(`booking_media_reviews/${v1AdminId}`).set({
    venueId: adminVenueId,
    ownerId: adminOwnerUid,
    path: v1AdminPath,
    type: 'image/jpeg',
    status: 'pending',
  });

  // Spy on Storage.File.prototype.exists to PROVE Pre-Auth Oracle is closed
  const FileCtor = bucket.file('spy').constructor;
  const origExists = FileCtor.prototype.exists;
  let storageExistsCalls = 0;
  t.mock.method(FileCtor.prototype, 'exists', async function (...args) {
    storageExistsCalls++;
    return origExists.apply(this, args);
  });

  // 1) Unauthenticated caller -> rejected on all 4 functions with ZERO Storage calls
  storageExistsCalls = 0;
  await assert.rejects(
    callExt('reviewBookingExternalMedia', null, { mediaId: v3OwnerId, approved: true }),
    (err) => err.code === 'unauthenticated'
  );
  await assert.rejects(
    callFn('reviewBookingMedia', null, { mediaId: v1OwnerId, approved: true }),
    (err) => err.code === 'unauthenticated'
  );
  await assert.rejects(
    callFn('approveBookingVenue', null, { venueId: ownerVenueId, publish: true }),
    (err) => err.code === 'unauthenticated'
  );
  await assert.rejects(
    callFn('reviewBookingOwnershipProof', null, { venueId: ownerVenueId, approved: true }),
    (err) => err.code === 'unauthenticated'
  );
  assert.equal(storageExistsCalls, 0, 'Unauthenticated callers must trigger 0 Storage reads');

  // 2) Non-admin signed-in user -> permission-denied on BOTH existing and non-existing IDs, ZERO Storage calls
  storageExistsCalls = 0;
  for (const mediaId of [v3OwnerId, 'non_existent_doc_xyz']) {
    await assert.rejects(
      callExt('reviewBookingExternalMedia', regularUid, { mediaId, approved: true }),
      (err) => err.code === 'permission-denied' && err.message.includes('صلاحية الإدارة')
    );
  }
  for (const mediaId of [v1OwnerId, 'non_existent_v1_xyz']) {
    await assert.rejects(
      callFn('reviewBookingMedia', regularUid, { mediaId, approved: true }),
      (err) => err.code === 'permission-denied' && err.message.includes('صلاحية الإدارة')
    );
  }
  for (const venueId of [ownerVenueId, 'non_existent_venue_xyz']) {
    await assert.rejects(
      callFn('approveBookingVenue', regularUid, { venueId, publish: true }),
      (err) => err.code === 'permission-denied' && err.message.includes('صلاحية الإدارة')
    );
  }
  await assert.rejects(
    callFn('reviewBookingOwnershipProof', regularUid, { venueId: ownerVenueId, approved: true }),
    (err) => err.code === 'permission-denied' && err.message.includes('صلاحية الإدارة')
  );
  assert.equal(storageExistsCalls, 0, 'Non-admin callers must trigger 0 Storage reads');

  // 3) Venue owner (non-admin) trying to self-approve -> permission-denied
  await assert.rejects(
    callExt('reviewBookingExternalMedia', ownerUid, { mediaId: v3OwnerId, approved: true }),
    (err) => err.code === 'permission-denied'
  );
  await assert.rejects(
    callFn('reviewBookingMedia', ownerUid, { mediaId: v1OwnerId, approved: true }),
    (err) => err.code === 'permission-denied'
  );

  // 4) Admin who OWNS the venue (Option A SoD) -> REJECTED across ALL 4 functions
  await assert.rejects(
    callExt('reviewBookingExternalMedia', adminOwnerUid, { mediaId: v3AdminId, approved: true }),
    (err) => err.code === 'failed-precondition' && err.message.includes('مراجعة إدارية مستقلة مطلوبة')
  );
  await assert.rejects(
    callFn('reviewBookingMedia', adminOwnerUid, { mediaId: v1AdminId, approved: true }),
    (err) => err.code === 'failed-precondition' && err.message.includes('مراجعة إدارية مستقلة مطلوبة')
  );
  await assert.rejects(
    callFn('approveBookingVenue', adminOwnerUid, { venueId: adminVenueId, publish: true }),
    (err) => err.code === 'failed-precondition' && err.message.includes('مراجعة إدارية مستقلة مطلوبة')
  );
  await assert.rejects(
    callFn('reviewBookingOwnershipProof', adminOwnerUid, { venueId: adminVenueId, approved: true }),
    (err) => err.code === 'failed-precondition' && err.message.includes('مراجعة إدارية مستقلة مطلوبة')
  );

  // 5) Schema M1 check: legacy reviewBookingMedia MUST reject v3 doc
  await assert.rejects(
    callFn('reviewBookingMedia', adminIndepUid, { mediaId: v3OwnerId, approved: true }),
    (err) => err.code === 'failed-precondition' && err.message.includes('الوسائط الخارجية')
  );

  // 6) Edge cases for independent admin: missing doc, unsupported schema, missing owner
  await assert.rejects(
    callExt('reviewBookingExternalMedia', adminIndepUid, { mediaId: 'does_not_exist_123', approved: true }),
    (err) => err.code === 'failed-precondition' && err.message.includes('غير موجود')
  );
  const badSchemaId = `${prefix}_bad_schema`;
  await db.doc(`booking_media_reviews/${badSchemaId}`).set({
    schemaVersion: 99,
    kind: 'venue',
    venueId: ownerVenueId,
    ownerUid,
    path: v3OwnerPath,
    status: 'pending',
  });
  await assert.rejects(
    callExt('reviewBookingExternalMedia', adminIndepUid, { mediaId: badSchemaId, approved: true }),
    (err) => err.code === 'failed-precondition' && err.message.includes('مخطط طلب الوسائط غير مدعوم')
  );
  const missingOwnerId = `${prefix}_no_owner`;
  await db.doc(`booking_media_reviews/${missingOwnerId}`).set({
    schemaVersion: 3,
    kind: 'venue',
    venueId: ownerVenueId,
    path: v3OwnerPath,
    status: 'pending',
  });
  await assert.rejects(
    callExt('reviewBookingExternalMedia', adminIndepUid, { mediaId: missingOwnerId, approved: false }),
    (err) => err.code === 'failed-precondition' && err.message.includes('بيانات مالك الوسائط غير مكتملة')
  );

  // 7) Independent admin SUCCEEDS on normal owner's v3 media, v1 media, ownership proof, and venue approval
  const resV3 = await callExt('reviewBookingExternalMedia', adminIndepUid, {
    mediaId: v3OwnerId,
    approved: true,
  });
  assert.deepEqual(resV3, { ok: true });

  // Re-approving same non-pending doc MUST fail with clear Arabic message
  await assert.rejects(
    callExt('reviewBookingExternalMedia', adminIndepUid, { mediaId: v3OwnerId, approved: true }),
    (err) => err.code === 'failed-precondition' && err.message.includes('لم يعد بانتظار المراجعة')
  );

  const resV1 = await callFn('reviewBookingMedia', adminIndepUid, {
    mediaId: v1OwnerId,
    approved: true,
  });
  assert.deepEqual(resV1, { ok: true });

  const resProof = await callFn('reviewBookingOwnershipProof', adminIndepUid, {
    venueId: ownerVenueId,
    approved: true,
    reason: 'تم التحقق من إثبات الملكية',
  });
  assert.deepEqual(resProof, { ok: true });

  const resVenue = await callFn('approveBookingVenue', adminIndepUid, {
    venueId: ownerVenueId,
    publish: true,
    overrideReason: 'phase7 validation',
  });
  assert.deepEqual(resVenue, { ok: true, venueId: ownerVenueId, active: true });

  const updatedVenue = (await db.doc(`booking_venues/${ownerVenueId}`).get()).data();
  assert.ok(updatedVenue.mediaPaths.includes(v3OwnerPath));
  assert.ok(updatedVenue.mediaPaths.includes(v1OwnerPath));
});
