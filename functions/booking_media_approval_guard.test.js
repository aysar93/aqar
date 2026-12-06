const test = require('node:test');
const assert = require('node:assert/strict');
const {
  isCanonicalVenueMediaPath,
  verifyPendingVenueMediaInStorage,
  selectApprovableVenueMedia,
} = require('./booking_media_approval_guard');

const VENUE = 'venue_1';
const OWNER = 'owner_1';

test('Approval Guard: approves existing valid v3 & legacy v1 files and preserves existing mediaPaths without duplicates', async () => {
  const existingPath = `booking_media_v3/${VENUE}/${OWNER}/old1.jpg`;
  const validV3 = `booking_media_v3/${VENUE}/${OWNER}/m1.jpg`;
  const validLegacy = `booking_media/${VENUE}/${OWNER}/leg1.mp4`;
  const existingInStorage = new Set([validV3, validLegacy, existingPath]);

  const docs = [
    { id: 'm1', data: () => ({ schemaVersion: 3, venueId: VENUE, ownerUid: OWNER, type: 'image/jpeg', status: 'pending', path: validV3 }) },
    { id: 'leg1', data: () => ({ venueId: VENUE, ownerId: OWNER, type: 'video/mp4', status: 'under_review', path: validLegacy }) },
    { id: 'old1', data: () => ({ schemaVersion: 3, venueId: VENUE, ownerUid: OWNER, type: 'image/jpeg', status: 'pending', path: existingPath }) },
  ];

  const verified = await verifyPendingVenueMediaInStorage({
    docs,
    venueId: VENUE,
    ownerId: OWNER,
    fileExistsFn: async (p) => existingInStorage.has(p),
  });

  const { approvedDocIds, approvedMediaPaths } = selectApprovableVenueMedia({
    docs,
    venueId: VENUE,
    ownerId: OWNER,
    existingMediaPaths: [existingPath],
    verifiedStoragePaths: verified,
  });

  assert.deepEqual(approvedDocIds, ['m1', 'leg1', 'old1']);
  assert.deepEqual(approvedMediaPaths, [validV3, validLegacy]);
  assert.equal(approvedMediaPaths.includes(existingPath), false);
});

test('Approval Guard: rejects missing Storage file, non-canonical path, and other-venue/other-owner files', async () => {
  const missingPath = `booking_media_v3/${VENUE}/${OWNER}/missing1.jpg`;
  const nonCanonicalPath = `booking_media_v3/${VENUE}/${OWNER}/../evil.jpg`;
  const otherVenuePath = `booking_media_v3/venue_other/${OWNER}/m2.jpg`;
  const otherOwnerPath = `booking_media_v3/${VENUE}/owner_other/m3.jpg`;
  const existingInStorage = new Set([nonCanonicalPath, otherVenuePath, otherOwnerPath]);

  const docs = [
    { id: 'missing1', data: () => ({ schemaVersion: 3, venueId: VENUE, ownerUid: OWNER, type: 'image/jpeg', status: 'pending', path: missingPath }) },
    { id: 'evil', data: () => ({ schemaVersion: 3, venueId: VENUE, ownerUid: OWNER, type: 'image/jpeg', status: 'pending', path: nonCanonicalPath }) },
    { id: 'm2', data: () => ({ schemaVersion: 3, venueId: 'venue_other', ownerUid: OWNER, type: 'image/jpeg', status: 'pending', path: otherVenuePath }) },
    { id: 'm3', data: () => ({ schemaVersion: 3, venueId: VENUE, ownerUid: 'owner_other', type: 'image/jpeg', status: 'pending', path: otherOwnerPath }) },
  ];

  const verified = await verifyPendingVenueMediaInStorage({
    docs,
    venueId: VENUE,
    ownerId: OWNER,
    fileExistsFn: async (p) => existingInStorage.has(p),
  });
  assert.equal(verified.size, 0);

  const result = selectApprovableVenueMedia({
    docs,
    venueId: VENUE,
    ownerId: OWNER,
    existingMediaPaths: [],
    verifiedStoragePaths: verified,
  });
  assert.deepEqual(result.approvedDocIds, []);
  assert.deepEqual(result.approvedMediaPaths, []);
});

test('Approval Guard: skips uploading, rejected, delete_pending, and deleted statuses even if file exists in Storage', async () => {
  const statuses = ['uploading', 'rejected', 'delete_pending', 'deleted'];
  const docs = statuses.map((status, idx) => ({
    id: `m_${idx}`,
    data: () => ({
      schemaVersion: 3,
      venueId: VENUE,
      ownerUid: OWNER,
      type: 'image/jpeg',
      status,
      path: `booking_media_v3/${VENUE}/${OWNER}/m_${idx}.jpg`,
    }),
  }));

  const verified = await verifyPendingVenueMediaInStorage({
    docs,
    venueId: VENUE,
    ownerId: OWNER,
    fileExistsFn: async () => true,
  });
  assert.equal(verified.size, 0);

  const result = selectApprovableVenueMedia({
    docs,
    venueId: VENUE,
    ownerId: OWNER,
    existingMediaPaths: [],
    verifiedStoragePaths: verified,
  });
  assert.deepEqual(result.approvedDocIds, []);
  assert.deepEqual(result.approvedMediaPaths, []);
});

test('Approval Guard: supports venue with no media and blocks TOCTOU path mutation between pre-check and transaction', async () => {
  const emptyVerified = await verifyPendingVenueMediaInStorage({
    docs: [],
    venueId: VENUE,
    ownerId: OWNER,
    fileExistsFn: async () => true,
  });
  const emptyResult = selectApprovableVenueMedia({
    docs: [],
    venueId: VENUE,
    ownerId: OWNER,
    existingMediaPaths: [],
    verifiedStoragePaths: emptyVerified,
  });
  assert.deepEqual(emptyResult, { approvedDocIds: [], approvedMediaPaths: [] });

  // TOCTOU: path verified as m9.jpg before tx, mutated inside tx
  const preVerified = new Map([['m9', `booking_media_v3/${VENUE}/${OWNER}/m9.jpg`]]);
  const mutatedDocs = [
    { id: 'm9', data: () => ({ schemaVersion: 3, venueId: VENUE, ownerUid: OWNER, type: 'image/png', status: 'pending', path: `booking_media_v3/${VENUE}/${OWNER}/m9.png` }) },
  ];
  const toctouResult = selectApprovableVenueMedia({
    docs: mutatedDocs,
    venueId: VENUE,
    ownerId: OWNER,
    existingMediaPaths: [],
    verifiedStoragePaths: preVerified,
  });
  assert.deepEqual(toctouResult, { approvedDocIds: [], approvedMediaPaths: [] });
  assert.equal(isCanonicalVenueMediaPath({ schemaVersion: 3, venueId: VENUE, ownerUid: OWNER, type: 'image/jpeg', path: 'https://evil.test/x.jpg' }, 'x', VENUE, OWNER), false);
});
