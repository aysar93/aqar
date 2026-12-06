const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc, deleteDoc } = require('firebase/firestore');

const PROJECT_ID = 'demo-aqar-staging-accounts-sec';
const RULES_PATH = path.resolve(__dirname, '../../firestore.rules');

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
});

test.after(async () => {
  if (testEnv) await testEnv.cleanup();
});

test.beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users', 'uat_owner_1'), {
      name: 'UAT Venue Owner',
      email: 'uat.owner@staging.aqar.test',
      isAdmin: false,
      isBlocked: false,
      accountType: 'user',
      accountMode: 'user',
      isStagingTestAccount: true,
    });
    await setDoc(doc(db, 'users', 'uat_admin_1'), {
      name: 'UAT Staging Admin',
      email: 'uat.admin@staging.aqar.test',
      isAdmin: true,
      isBlocked: false,
      accountType: 'user',
      accountMode: 'user',
      isStagingTestAccount: true,
    });
    await setDoc(doc(db, 'users', 'uat_user_1'), {
      name: 'UAT Normal User',
      email: 'uat.user@staging.aqar.test',
      isAdmin: false,
      isBlocked: false,
      accountType: 'user',
      accountMode: 'user',
      isStagingTestAccount: true,
    });
    await setDoc(doc(db, 'users', 'real_user_1'), {
      name: 'Real Staging User',
      email: 'real@example.com',
      isAdmin: false,
      isBlocked: false,
      accountType: 'user',
      accountMode: 'user',
    });
    await setDoc(doc(db, 'booking_venues', 'venue_uat_1'), {
      ownerId: 'uat_owner_1',
      name: 'UAT Chalet',
      active: true,
      verificationStatus: 'verified',
      mediaPaths: ['booking_media_v3/venue_uat_1/uat_owner_1/approved1.jpg'],
    });
    await setDoc(doc(db, 'booking_media_reviews', 'pending1'), {
      schemaVersion: 3,
      kind: 'venue',
      venueId: 'venue_uat_1',
      ownerId: 'uat_owner_1',
      ownerUid: 'uat_owner_1',
      status: 'pending',
      path: 'booking_media_v3/venue_uat_1/uat_owner_1/pending1.jpg',
    });
    await setDoc(doc(db, 'booking_media_reviews', 'approved1'), {
      schemaVersion: 3,
      kind: 'venue',
      venueId: 'venue_uat_1',
      ownerId: 'uat_owner_1',
      ownerUid: 'uat_owner_1',
      status: 'approved',
      path: 'booking_media_v3/venue_uat_1/uat_owner_1/approved1.jpg',
    });
  });
});

test('Test Accounts Security 1-5: Owner & Normal User cannot self-escalate or approve media; only Admin has admin read/authority', async () => {
  const ownerDb = testEnv.authenticatedContext('uat_owner_1').firestore();
  const userDb = testEnv.authenticatedContext('uat_user_1').firestore();
  const adminDb = testEnv.authenticatedContext('uat_admin_1').firestore();

  // 1. Owner cannot grant self Admin
  await assertFails(updateDoc(doc(ownerDb, 'users', 'uat_owner_1'), { isAdmin: true }));
  // 2. Normal User cannot change own role or create an admin user doc
  await assertFails(updateDoc(doc(userDb, 'users', 'uat_user_1'), { isAdmin: true }));
  await assertFails(updateDoc(doc(userDb, 'users', 'uat_user_1'), { accountType: 'admin' }));
  await assertFails(setDoc(doc(testEnv.authenticatedContext('brand_new_uid').firestore(), 'users', 'brand_new_uid'), {
    name: 'Escalator',
    isAdmin: true,
    isBlocked: false,
    accountType: 'user',
    accountMode: 'user',
  }));
  // 3. Normal User cannot approve media or read pending media
  await assertFails(updateDoc(doc(userDb, 'booking_media_reviews', 'pending1'), { status: 'approved' }));
  await assertFails(getDoc(doc(userDb, 'booking_media_reviews', 'pending1')));
  await assertSucceeds(getDoc(doc(userDb, 'booking_media_reviews', 'approved1')));
  // 4. Owner cannot self-approve media or write venue directly
  await assertFails(updateDoc(doc(ownerDb, 'booking_media_reviews', 'pending1'), { status: 'approved' }));
  await assertFails(updateDoc(doc(ownerDb, 'booking_venues', 'venue_uat_1'), { mediaPaths: ['booking_media_v3/venue_uat_1/uat_owner_1/pending1.jpg'] }));
  await assertSucceeds(getDoc(doc(ownerDb, 'booking_media_reviews', 'pending1')));
  // 5. Admin can read pending media and admin-only audit collections; Normal User & Owner cannot
  await assertSucceeds(getDoc(doc(adminDb, 'booking_media_reviews', 'pending1')));
  await assertSucceeds(getDoc(doc(adminDb, 'users', 'uat_owner_1')));
  await assertFails(getDoc(doc(userDb, 'users', 'uat_owner_1')));
  await assertFails(getDoc(doc(ownerDb, 'users', 'uat_user_1')));
});

test('Test Accounts Security 7-8: Accounts are independent and deleting a test account does not affect real accounts', async () => {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await deleteDoc(doc(db, 'users', 'uat_user_1'));
    const deletedTest = await getDoc(doc(db, 'users', 'uat_user_1'));
    const realUser = await getDoc(doc(db, 'users', 'real_user_1'));
    const ownerUser = await getDoc(doc(db, 'users', 'uat_owner_1'));
    const adminUser = await getDoc(doc(db, 'users', 'uat_admin_1'));

    assert.equal(deletedTest.exists(), false);
    assert.equal(realUser.exists(), true);
    assert.equal(realUser.data().email, 'real@example.com');
    assert.equal(ownerUser.exists(), true);
    assert.equal(adminUser.exists(), true);
  });
});
