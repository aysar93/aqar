const { test, before, after } = require('node:test');
const { readFileSync } = require('node:fs');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, setDoc, updateDoc, deleteDoc } = require('firebase/firestore');

let env;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-aqar',
    firestore: {
      host: '127.0.0.1',
      port: Number((process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080').split(':')[1]) || 8080,
      rules: readFileSync('firestore.rules', 'utf8'),
    },
  });
});
after(async () => env.cleanup());

test('booking_reels venue linking security: admin can create/link/unlink/delete; non-admin cannot tamper with admin reels or forge venue links', async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, 'users/admin1'), { isAdmin: true, isBlocked: false });
    await setDoc(doc(db, 'users/user1'), { isAdmin: false, isBlocked: false });
    await setDoc(doc(db, 'users/owner1'), { isAdmin: false, isBlocked: false });
    await setDoc(doc(db, 'booking_venues/v_pub'), { ownerId: 'owner1', active: true, verificationStatus: 'verified', name: 'شاليه الحبانية' });
    await setDoc(doc(db, 'booking_venues/v_other'), { ownerId: 'admin1', active: true, verificationStatus: 'verified', name: 'مزرعة الاندلس' });
  });

  const adminDb = env.authenticatedContext('admin1').firestore();
  const userDb = env.authenticatedContext('user1').firestore();
  const ownerDb = env.authenticatedContext('owner1').firestore();

  // 1. Admin creates standalone reel (no venueId) -> ALLOWED
  await assertSucceeds(setDoc(doc(adminDb, 'booking_reels/ad_1'), {
    ownerId: 'admin1',
    title: 'إعلان مستقل',
    videoUrl: 'https://example.com/ad.mp4',
    venueId: '',
    venueName: '',
    active: true,
  }));

  // 2. Admin links it later to a published venue -> ALLOWED
  await assertSucceeds(updateDoc(doc(adminDb, 'booking_reels/ad_1'), {
    venueId: 'v_pub',
    venueName: 'شاليه الحبانية',
  }));

  // 3. Normal user CANNOT change venueId on admin reel -> DENIED
  await assertFails(updateDoc(doc(userDb, 'booking_reels/ad_1'), {
    venueId: 'v_other',
  }));

  // 4. Venue owner ALSO CANNOT change venueId on admin reel -> DENIED
  await assertFails(updateDoc(doc(ownerDb, 'booking_reels/ad_1'), {
    venueId: 'v_other',
  }));

  // 5. Normal user CANNOT delete admin reel -> DENIED
  await assertFails(deleteDoc(doc(userDb, 'booking_reels/ad_1')));

  // 6. Normal user CANNOT create standalone reel (empty venueId) -> DENIED
  await assertFails(setDoc(doc(userDb, 'booking_reels/user_ad'), {
    ownerId: 'user1',
    title: 'إعلان غير مصرح',
    videoUrl: 'https://example.com/x.mp4',
    venueId: '',
    active: true,
  }));

  // 7. Normal user CANNOT create reel linked to another owner's venue -> DENIED
  await assertFails(setDoc(doc(userDb, 'booking_reels/user_forged'), {
    ownerId: 'user1',
    title: 'ربط غير مصرح',
    videoUrl: 'https://example.com/x.mp4',
    venueId: 'v_pub',
    active: true,
  }));

  // 8. Admin unlinks venueId back to standalone -> ALLOWED
  await assertSucceeds(updateDoc(doc(adminDb, 'booking_reels/ad_1'), {
    venueId: '',
    venueName: '',
  }));

  // 9. Admin deletes reel -> ALLOWED
  await assertSucceeds(deleteDoc(doc(adminDb, 'booking_reels/ad_1')));
});

