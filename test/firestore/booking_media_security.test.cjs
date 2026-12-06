const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc } = require('firebase/firestore');

const PROJECT_ID = 'demo-aqar-media-security';
const RULES_PATH = path.resolve(__dirname, '..', '..', 'firestore.rules');

let testEnv;

test.before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules: fs.readFileSync(RULES_PATH, 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });

  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users', 'owner_1'), { isAdmin: false, isBlocked: false });
    await setDoc(doc(db, 'users', 'other_user'), { isAdmin: false, isBlocked: false });
    await setDoc(doc(db, 'users', 'admin_1'), { isAdmin: true, isBlocked: false });
    await setDoc(doc(db, 'booking_venues', 'venue_1'), {
      ownerId: 'owner_1',
      active: true,
      verificationStatus: 'verified',
    });
    await setDoc(doc(db, 'booking_media_reviews', 'pending_media_1'), {
      venueId: 'venue_1',
      ownerId: 'owner_1',
      kind: 'venue',
      status: 'pending',
      path: 'booking_media_v3/venue_1/owner_1/pending.jpg',
    });
    await setDoc(doc(db, 'booking_media_reviews', 'approved_media_1'), {
      venueId: 'venue_1',
      ownerId: 'owner_1',
      kind: 'venue',
      status: 'approved',
      path: 'booking_media_v3/venue_1/owner_1/approved.jpg',
    });
  });
});

test.after(async () => {
  if (testEnv) await testEnv.cleanup();
});

const guestDb = () => testEnv.unauthenticatedContext().firestore();
const userDb = (uid) => testEnv.authenticatedContext(uid).firestore();

test('Media Review Security: owner cannot self-approve or write, non-owner/guest cannot read pending, approved is public', async () => {
  // Pending media: guest & other_user DENIED; owner & admin ALLOWED
  await assertFails(getDoc(doc(guestDb(), 'booking_media_reviews', 'pending_media_1')));
  await assertFails(getDoc(doc(userDb('other_user'), 'booking_media_reviews', 'pending_media_1')));
  await assertSucceeds(getDoc(doc(userDb('owner_1'), 'booking_media_reviews', 'pending_media_1')));
  await assertSucceeds(getDoc(doc(userDb('admin_1'), 'booking_media_reviews', 'pending_media_1')));

  // Approved media on active venue: public read ALLOWED
  await assertSucceeds(getDoc(doc(guestDb(), 'booking_media_reviews', 'approved_media_1')));

  // Owner & other_user CANNOT self-approve or tamper with booking_media_reviews directly (server-only writes!)
  await assertFails(updateDoc(doc(userDb('owner_1'), 'booking_media_reviews', 'pending_media_1'), { status: 'approved' }));
  await assertFails(setDoc(doc(userDb('owner_1'), 'booking_media_reviews', 'forged_media'), {
    venueId: 'venue_1', ownerId: 'owner_1', status: 'approved',
  }));
  await assertFails(updateDoc(doc(userDb('other_user'), 'booking_media_reviews', 'pending_media_1'), { status: 'rejected' }));
});
