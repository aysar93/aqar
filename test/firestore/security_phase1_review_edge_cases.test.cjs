const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc, collection, getDocs, query, where } = require('firebase/firestore');

const PROJECT_ID = 'demo-aqar-review-edge';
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
    await setDoc(doc(db, 'users', 'user_a'), { isAdmin: false, isBlocked: false });
    await setDoc(doc(db, 'users', 'user_b'), { isAdmin: false, isBlocked: false });
    await setDoc(doc(db, 'users', 'user_c'), { isAdmin: false, isBlocked: false });
    await setDoc(doc(db, 'users', 'admin_1'), { isAdmin: true, isBlocked: false });
    await setDoc(doc(db, 'users', 'owner_1'), { isAdmin: false, isBlocked: false });

    await setDoc(doc(db, 'offices', 'office_1'), { ownerId: 'owner_1', status: 'active', isVerified: true });
    await setDoc(doc(db, 'properties', 'prop_office'), { status: 'approved', userId: 'owner_1', publisherUid: 'owner_1', officeId: 'office_1' });
    await setDoc(doc(db, 'properties', 'prop_pending_secret'), { status: 'pending', userId: 'owner_1', publisherUid: 'owner_1' });
    await setDoc(doc(db, 'properties', 'prop_rejected_secret'), { status: 'rejected', userId: 'owner_1', publisherUid: 'owner_1' });

    // Mixed followers: 1 legacy auto-ID + 2 valid composite-ID followers
    await setDoc(doc(db, 'office_followers', 'legacy_auto_id_123'), { officeId: 'office_1', userId: 'user_a', isActive: true });
    await setDoc(doc(db, 'office_followers', 'office_1_user_b'), { officeId: 'office_1', userId: 'user_b', isActive: true });
    await setDoc(doc(db, 'office_followers', 'office_1_user_c'), { officeId: 'office_1', userId: 'user_c', isActive: true });

    // Booking reel with missing counter field (legacy reel)
    await setDoc(doc(db, 'booking_reels', 'reel_missing_counter'), { ownerId: 'owner_1', venueId: 'venue_1' });
  });
});

test.after(async () => {
  if (testEnv) await testEnv.cleanup();
});

const guestDb = () => testEnv.unauthenticatedContext().firestore();
const userDb = (uid) => testEnv.authenticatedContext(uid).firestore();

// =============================================================================
// Condition 1: properties get vs list (resource == null handled on get ONLY)
// =============================================================================
test('Condition 1 (P1-02): getDoc on non-existent property returns exists=false (NO PERMISSION_DENIED) while pending/rejected and list stay strictly protected', async () => {
  const guestMissing = await assertSucceeds(getDoc(doc(guestDb(), 'properties', 'does_not_exist_999')));
  assert.equal(guestMissing.exists(), false);

  const userMissing = await assertSucceeds(getDoc(doc(userDb('user_a'), 'properties', 'does_not_exist_999')));
  assert.equal(userMissing.exists(), false);

  // Existing pending & rejected properties STILL DENIED to guest & non-owner
  await assertFails(getDoc(doc(guestDb(), 'properties', 'prop_pending_secret')));
  await assertFails(getDoc(doc(userDb('user_a'), 'properties', 'prop_pending_secret')));
  await assertFails(getDoc(doc(guestDb(), 'properties', 'prop_rejected_secret')));
  await assertFails(getDoc(doc(userDb('user_a'), 'properties', 'prop_rejected_secret')));

  // Owner & Admin still allowed
  await assertSucceeds(getDoc(doc(userDb('owner_1'), 'properties', 'prop_pending_secret')));
  await assertSucceeds(getDoc(doc(userDb('admin_1'), 'properties', 'prop_rejected_secret')));

  // list cannot expose private properties; approved-only list succeeds
  await assertFails(getDocs(collection(guestDb(), 'properties')));
  await assertFails(getDocs(query(collection(guestDb(), 'properties'), where('status', '==', 'pending'))));
  const approvedList = await assertSucceeds(getDocs(query(collection(guestDb(), 'properties'), where('status', '==', 'approved'))));
  assert.equal(approvedList.docs.every((d) => d.data().status === 'approved'), true);
});

// =============================================================================
// Condition 3: mixed legacy + composite office_followers fanout isolation
// =============================================================================
test('Condition 3 (P0-01): legacy auto-ID follower is rejected by rules, does NOT break other composite-ID followers, and original legacy doc is untouched', async () => {
  // Direct attempt for legacy auto-ID follower MUST still be rejected by rules (security preserved!)
  await assertFails(setDoc(doc(userDb('owner_1'), 'notifications', 'notif_legacy_follower'), {
    userId: 'user_a', type: 'property', isOfficeFollowerNotification: true,
    officeId: 'office_1', propertyId: 'prop_office',
    title: 'عقار جديد', message: 'نشر المكتب عقاراً جديداً',
  }));

  // Non-follower (admin_1 is not following office_1) MUST be rejected
  await assertFails(setDoc(doc(userDb('owner_1'), 'notifications', 'notif_non_follower'), {
    userId: 'admin_1', type: 'property', isOfficeFollowerNotification: true,
    officeId: 'office_1', propertyId: 'prop_office',
    title: 'عقار جديد', message: 'محاولة تزوير',
  }));

  // Simulate independent per-follower fanout (matching updated add_property_screen.dart & notification_service.dart)
  const ownerDb = userDb('owner_1');
  const followersSnap = await assertSucceeds(getDocs(
    query(collection(ownerDb, 'office_followers'), where('officeId', '==', 'office_1'), where('isActive', '==', true))
  ));
  assert.equal(followersSnap.size, 3);

  let createdCount = 0;
  let skippedLegacy = 0;
  for (const fDoc of followersSnap.docs) {
    const uid = fDoc.data().userId;
    const expectedId = `office_1_${uid}`;
    if (fDoc.id !== expectedId) {
      skippedLegacy++;
      continue;
    }
    await assertSucceeds(setDoc(doc(ownerDb, 'notifications', `notif_fanout_${uid}`), {
      userId: uid, type: 'property', isOfficeFollowerNotification: true,
      officeId: 'office_1', propertyId: 'prop_office',
      title: 'عقار جديد', message: 'تم نشر عقار جديد',
    }));
    createdCount++;
  }

  assert.equal(skippedLegacy, 1, 'Legacy auto-ID follower must be skipped safely');
  assert.equal(createdCount, 2, 'Both composite-ID followers (user_b, user_c) must receive notifications');

  // Verify original legacy office_followers doc was NOT deleted or altered
  const legacyStillThere = await assertSucceeds(getDoc(doc(ownerDb, 'office_followers', 'legacy_auto_id_123')));
  assert.equal(legacyStillThere.exists(), true);
  assert.equal(legacyStillThere.data().isActive, true);
});

// =============================================================================
// Existing Edge Cases 3, 4 & Condition 2 (3-doc booking_categories + server check)
// =============================================================================
test('Edge Case 3 (P1-01): booking_reel without initial likesCount allows 0->1 increment and blocks extra field injection', async () => {
  await assertSucceeds(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_missing_counter'), { likesCount: 1 }));
  await assertFails(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_missing_counter'), { likesCount: 2, title: 'Hacked' }));
});

test('Edge Case 4 (P0-01): normal user cannot update someone else notification or forge chat update for non-admin', async () => {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'notifications', 'chat_user_a_owner_1'), {
      userId: 'owner_1', chatId: 'user_a', type: 'chat_message', target: 'user',
      title: 'Old', message: 'Old',
    });
  });
  await assertFails(updateDoc(doc(userDb('user_a'), 'notifications', 'chat_user_a_owner_1'), {
    message: 'Tampered chat update to non-admin',
  }));
});

test('Condition 2 (P1-03): admin saves chalet/farm/hall/other to public+legacy and audit to admin-only; hall stays 100000 across old & new clients and server logic', async () => {
  const cleanPolicy = {
    chalet: { name: 'شاليه', deposit: 50000 },
    farm: { name: 'مزرعة', deposit: 50000 },
    hall: { name: 'قاعة', deposit: 100000 },
    other: { name: 'أخرى', deposit: 50000 },
  };
  await assertSucceeds(setDoc(doc(userDb('admin_1'), 'settings', 'booking_categories_public'), cleanPolicy));
  await assertSucceeds(setDoc(doc(userDb('admin_1'), 'settings', 'booking_categories'), cleanPolicy));
  await assertSucceeds(setDoc(doc(userDb('admin_1'), 'settings', 'booking_categories_audit'), {
    updatedBy: 'admin_1',
    history: [{ action: 'update_deposit_policy', actorUid: 'admin_1', after: { hall: 100000 } }],
  }));

  // Old app (reading settings/booking_categories) & New app (reading settings/booking_categories_public)
  const oldAppSnap = await assertSucceeds(getDoc(doc(guestDb(), 'settings', 'booking_categories')));
  const newAppSnap = await assertSucceeds(getDoc(doc(userDb('user_a'), 'settings', 'booking_categories_public')));

  for (const snap of [oldAppSnap, newAppSnap]) {
    assert.equal(snap.data().chalet.deposit, 50000);
    assert.equal(snap.data().farm.deposit, 50000);
    assert.equal(snap.data().hall.deposit, 100000);
    assert.equal(snap.data().other.deposit, 50000);
    assert.equal('history' in snap.data(), false);
    assert.equal('updatedBy' in snap.data(), false);
    assert.equal('actorUid' in snap.data(), false);
  }

  // Server createBooking extraction logic (matching functions/booking_functions.js:905-912)
  const readCatDeposit = (catData, category) => {
    const conf = catData && catData[category];
    if (conf && Number.isSafeInteger(conf.deposit) && conf.deposit > 0) return conf.deposit;
    if (Number.isSafeInteger(conf) && conf > 0) return conf;
    return null;
  };
  assert.equal(readCatDeposit(newAppSnap.data(), 'hall'), 100000);
  assert.equal(readCatDeposit(oldAppSnap.data(), 'hall'), 100000);
  assert.equal(readCatDeposit({ hall: 100000 }, 'hall'), 100000, 'Legacy int format also supported');

  // Audit doc remains strictly admin-only
  await assertFails(getDoc(doc(guestDb(), 'settings', 'booking_categories_audit')));
  await assertFails(getDoc(doc(userDb('user_a'), 'settings', 'booking_categories_audit')));
  await assertSucceeds(getDoc(doc(userDb('admin_1'), 'settings', 'booking_categories_audit')));
});
