const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');
const {
  doc,
  getDoc,
  setDoc,
  updateDoc,
  collection,
  query,
  where,
  getDocs,
} = require('firebase/firestore');

const PROJECT_ID = 'demo-aqar-phase1-security';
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
    // Users
    await setDoc(doc(db, 'users', 'user_a'), { isAdmin: false, isBlocked: false, name: 'User A' });
    await setDoc(doc(db, 'users', 'user_b'), { isAdmin: false, isBlocked: false, name: 'User B' });
    await setDoc(doc(db, 'users', 'owner_1'), { isAdmin: false, isBlocked: false, name: 'Owner 1' });
    await setDoc(doc(db, 'users', 'blocked_1'), { isAdmin: false, isBlocked: true, name: 'Blocked 1' });
    await setDoc(doc(db, 'users', 'admin_1'), { isAdmin: true, isBlocked: false, name: 'Admin 1' });
    await setDoc(doc(db, 'users', 'blocked_admin'), { isAdmin: true, isBlocked: true, name: 'Blocked Admin' });

    // Properties (approved, pending, rejected)
    await setDoc(doc(db, 'properties', 'prop_approved'), {
      status: 'approved',
      userId: 'owner_1',
      publisherUid: 'owner_1',
      title: 'Approved House',
    });
    await setDoc(doc(db, 'properties', 'prop_pending'), {
      status: 'pending',
      userId: 'owner_1',
      publisherUid: 'owner_1',
      title: 'Pending House',
    });
    await setDoc(doc(db, 'properties', 'prop_rejected'), {
      status: 'rejected',
      userId: 'owner_1',
      publisherUid: 'owner_1',
      title: 'Rejected House',
    });
    await setDoc(doc(db, 'properties', 'prop_office_1'), {
      status: 'approved',
      userId: 'owner_1',
      publisherUid: 'owner_1',
      officeId: 'office_verified_1',
      title: 'Office House',
    });

    // Comment & reply for P0-01 verification
    await setDoc(doc(db, 'properties', 'prop_approved', 'comments', 'comment_by_a'), {
      userId: 'user_a',
      text: 'Nice house!',
    });
    await setDoc(doc(db, 'properties', 'prop_approved', 'comments', 'comment_by_a', 'replies', 'reply_by_b'), {
      userId: 'user_b',
      text: 'Thanks!',
    });

    // Verified office + active follower for P0-01
    await setDoc(doc(db, 'offices', 'office_verified_1'), {
      ownerId: 'owner_1',
      status: 'active',
      isVerified: true,
      name: 'Verified Office',
    });
    await setDoc(doc(db, 'offices', 'office_unverified_1'), {
      ownerId: 'owner_1',
      status: 'active',
      isVerified: false,
      name: 'Unverified Office',
    });
    await setDoc(doc(db, 'office_followers', 'office_verified_1_user_a'), {
      officeId: 'office_verified_1',
      userId: 'user_a',
      isActive: true,
    });

    // Booking reel for P1-01
    await setDoc(doc(db, 'booking_reels', 'reel_1'), {
      ownerId: 'owner_1',
      venueId: 'venue_1',
      title: 'Chalet Tour',
      likesCount: 5,
      commentsCount: 2,
      sharesCount: 1,
      viewsCount: 10,
    });
    await setDoc(doc(db, 'booking_reels', 'reel_zero'), {
      ownerId: 'owner_1',
      venueId: 'venue_1',
      title: 'Zero Counters Reel',
      likesCount: 0,
      commentsCount: 0,
      sharesCount: 0,
      viewsCount: 0,
    });

    // Settings docs for P1-03 (3-document backward-compatible architecture)
    await setDoc(doc(db, 'settings', 'booking_categories'), {
      chalet: { name: 'شاليه', deposit: 50000 },
      farm: { name: 'مزرعة', deposit: 50000 },
      hall: { name: 'قاعة', deposit: 100000 },
      other: { name: 'أخرى', deposit: 50000 },
    });
    await setDoc(doc(db, 'settings', 'booking_categories_public'), {
      chalet: { name: 'شاليه', deposit: 50000 },
      farm: { name: 'مزرعة', deposit: 50000 },
      hall: { name: 'قاعة', deposit: 100000 },
      other: { name: 'أخرى', deposit: 50000 },
    });
    await setDoc(doc(db, 'settings', 'booking_categories_audit'), {
      updatedBy: 'admin_1',
      history: [{ action: 'update_deposit_policy', actorUid: 'admin_1' }],
    });
  });
});

test.after(async () => {
  if (testEnv) await testEnv.cleanup();
});

const guestDb = () => testEnv.unauthenticatedContext().firestore();
const userDb = (uid) => testEnv.authenticatedContext(uid).firestore();

// =============================================================================
// A. P0-01 — notifications create hardening
// =============================================================================
test('P0-01: denies forged, arbitrary, booking, and blocked-user notification creation', async () => {
  // Guest denied
  await assertFails(setDoc(doc(guestDb(), 'notifications', 'notif_guest'), {
    userId: 'user_b', type: 'general', title: 'Spam', message: 'Hi',
  }));

  // Normal user cannot forge general notification to another user
  await assertFails(setDoc(doc(userDb('user_a'), 'notifications', 'notif_forge_user'), {
    userId: 'user_b', type: 'general', title: 'Fake Admin', message: 'You won!',
  }));

  // Normal user cannot forge broadcast notification to all
  await assertFails(setDoc(doc(userDb('user_a'), 'notifications', 'notif_forge_all'), {
    userId: 'all', type: 'general', title: 'Broadcast', message: 'Spam all',
  }));

  // Normal user cannot forge booking notification
  await assertFails(setDoc(doc(userDb('user_a'), 'notifications', 'booking_fake_1'), {
    userId: 'user_b', type: 'booking', bookingId: 'b1', title: 'Booked', message: 'Fake',
  }));

  // Normal user cannot abuse chat_message to target a non-admin victim
  await assertFails(setDoc(doc(userDb('user_a'), 'notifications', 'chat_user_a_user_b'), {
    userId: 'user_b', chatId: 'user_a', type: 'chat_message', target: 'user',
    title: 'رسالة جديدة', message: 'Spam victim',
  }));

  // Normal user cannot forge comment notification for non-existent comment
  await assertFails(setDoc(doc(userDb('user_a'), 'notifications', 'notif_fake_comment'), {
    userId: 'owner_1', type: 'comment', propertyId: 'prop_approved', commentId: 'does_not_exist',
    title: 'تعليق جديد', message: 'Fake comment',
  }));

  // User B cannot forge comment notification referencing User A's comment
  await assertFails(setDoc(doc(userDb('user_b'), 'notifications', 'notif_stolen_comment'), {
    userId: 'owner_1', type: 'comment', propertyId: 'prop_approved', commentId: 'comment_by_a',
    title: 'تعليق جديد', message: 'Stolen comment',
  }));

  // Normal user cannot forge office follower notification for non-follower
  await assertFails(setDoc(doc(userDb('owner_1'), 'notifications', 'notif_non_follower'), {
    userId: 'user_b', type: 'property', isOfficeFollowerNotification: true,
    officeId: 'office_verified_1', propertyId: 'prop_office_1',
    title: 'عقار جديد', message: 'Spam non-follower',
  }));

  // Blocked user cannot create even a chat notification to admin
  await assertFails(setDoc(doc(userDb('blocked_1'), 'notifications', 'chat_blocked_1_admin_1'), {
    userId: 'admin_1', chatId: 'blocked_1', type: 'chat_message', target: 'user',
    title: 'رسالة جديدة', message: 'Blocked user msg',
  }));
});

test('P0-01: preserves all legitimate notification flows (chat->admin, comment, reply, verified office follower, admin)', async () => {
  // 1. Legitimate chat notification to admin
  await assertSucceeds(setDoc(doc(userDb('user_a'), 'notifications', 'chat_user_a_admin_1'), {
    userId: 'admin_1', chatId: 'user_a', type: 'chat_message', target: 'user',
    title: 'رسالة جديدة', message: 'مرحبا بالدعم', unreadCount: 1, isRead: false,
  }));

  // 2. Legitimate comment notification to property owner
  await assertSucceeds(setDoc(doc(userDb('user_a'), 'notifications', 'notif_legit_comment'), {
    userId: 'owner_1', type: 'comment', propertyId: 'prop_approved', commentId: 'comment_by_a',
    title: 'تعليق جديد', message: 'علق مستخدم على عقارك',
  }));

  // 3. Legitimate reply notification to parent comment author
  await assertSucceeds(setDoc(doc(userDb('user_b'), 'notifications', 'notif_legit_reply'), {
    userId: 'user_a', type: 'reply', propertyId: 'prop_approved',
    commentId: 'comment_by_a', replyId: 'reply_by_b',
    title: 'رد جديد', message: 'رد مستخدم على تعليقك',
  }));

  // 4. Legitimate verified office follower notification
  await assertSucceeds(setDoc(doc(userDb('owner_1'), 'notifications', 'notif_legit_office'), {
    userId: 'user_a', type: 'property', isOfficeFollowerNotification: true,
    officeId: 'office_verified_1', propertyId: 'prop_office_1',
    title: 'عقار جديد من مكتب موثق', message: 'تمت إضافة عقار جديد',
  }));

  // 5. Legitimate admin notification
  await assertSucceeds(setDoc(doc(userDb('admin_1'), 'notifications', 'notif_admin_ok'), {
    userId: 'user_a', type: 'general', title: 'إشعار إداري', message: 'أهلاً بك',
  }));
});

// =============================================================================
// C. P1-01 — booking_reels strict counter updates
// =============================================================================
test('P1-01: blocks arbitrary, negative, float, multi-field, and owner counter tampering on booking_reels', async () => {
  // Guest denied
  await assertFails(updateDoc(doc(guestDb(), 'booking_reels', 'reel_1'), { likesCount: 6 }));

  // Blocked user denied
  await assertFails(updateDoc(doc(userDb('blocked_1'), 'booking_reels', 'reel_1'), { likesCount: 6 }));

  // Jump > 1 denied
  await assertFails(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { likesCount: 999999 }));
  await assertFails(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { likesCount: 7 }));

  // Negative value denied (0 -> -1)
  await assertFails(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_zero'), { likesCount: -1 }));

  // Non-integer (float / string) denied
  await assertFails(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { likesCount: 5.5 }));
  await assertFails(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { likesCount: '6' }));

  // Multi-field update denied
  await assertFails(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { likesCount: 6, commentsCount: 3 }));

  // Decrementing sharesCount or viewsCount denied
  await assertFails(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { sharesCount: 0 }));
  await assertFails(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { viewsCount: 9 }));

  // Venue owner cannot tamper with counters via owner update
  await assertFails(updateDoc(doc(userDb('owner_1'), 'booking_reels', 'reel_1'), { likesCount: 5000 }));
});

test('P1-01: allows legitimate ±1 like/comment, +1 share/view, owner metadata edit, and admin updates', async () => {
  await assertSucceeds(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { likesCount: 6 }));
  await assertSucceeds(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { likesCount: 5 }));
  await assertSucceeds(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { commentsCount: 3 }));
  await assertSucceeds(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { commentsCount: 2 }));
  await assertSucceeds(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { sharesCount: 2 }));
  await assertSucceeds(updateDoc(doc(userDb('user_a'), 'booking_reels', 'reel_1'), { viewsCount: 11 }));
  await assertSucceeds(updateDoc(doc(userDb('owner_1'), 'booking_reels', 'reel_1'), { title: 'Updated Chalet Tour' }));
  await assertSucceeds(updateDoc(doc(userDb('admin_1'), 'booking_reels', 'reel_1'), { likesCount: 100 }));
});

// =============================================================================
// D. P1-02 — properties read restriction for non-approved listings
// =============================================================================
test('P1-02: allows public read of approved properties, blocks guest/other reads of pending & rejected, allows owner & admin', async () => {
  // Approved: everyone can read
  await assertSucceeds(getDoc(doc(guestDb(), 'properties', 'prop_approved')));
  await assertSucceeds(getDoc(doc(userDb('user_a'), 'properties', 'prop_approved')));
  await assertSucceeds(getDoc(doc(userDb('owner_1'), 'properties', 'prop_approved')));
  await assertSucceeds(getDoc(doc(userDb('admin_1'), 'properties', 'prop_approved')));

  // Pending: guest and other user DENIED; owner and admin ALLOWED
  await assertFails(getDoc(doc(guestDb(), 'properties', 'prop_pending')));
  await assertFails(getDoc(doc(userDb('user_a'), 'properties', 'prop_pending')));
  await assertSucceeds(getDoc(doc(userDb('owner_1'), 'properties', 'prop_pending')));
  await assertSucceeds(getDoc(doc(userDb('admin_1'), 'properties', 'prop_pending')));

  // Rejected: guest and other user DENIED; owner and admin ALLOWED
  await assertFails(getDoc(doc(guestDb(), 'properties', 'prop_rejected')));
  await assertFails(getDoc(doc(userDb('user_a'), 'properties', 'prop_rejected')));
  await assertSucceeds(getDoc(doc(userDb('owner_1'), 'properties', 'prop_rejected')));
  await assertSucceeds(getDoc(doc(userDb('admin_1'), 'properties', 'prop_rejected')));

  // Queries: approved-only query succeeds for guest; unfiltered query fails for guest
  await assertSucceeds(getDocs(query(collection(guestDb(), 'properties'), where('status', '==', 'approved'))));
  await assertFails(getDocs(collection(guestDb(), 'properties')));
});

// =============================================================================
// E. P1-03 — 3-doc booking_categories architecture (public + legacy + admin-only audit)
// =============================================================================
test('P1-03: restricts settings/booking_categories_audit to active admin while keeping booking_categories & booking_categories_public clean and readable', async () => {
  // Admin-only audit doc containing updatedBy/history/actorUid
  await assertFails(getDoc(doc(guestDb(), 'settings', 'booking_categories_audit')));
  await assertFails(getDoc(doc(userDb('user_a'), 'settings', 'booking_categories_audit')));
  await assertFails(getDoc(doc(userDb('blocked_admin'), 'settings', 'booking_categories_audit')));
  await assertSucceeds(getDoc(doc(userDb('admin_1'), 'settings', 'booking_categories_audit')));

  // Clean public & legacy-compatible docs readable by guests & normal users (hall == 100000)
  const legacySnap = await assertSucceeds(getDoc(doc(guestDb(), 'settings', 'booking_categories')));
  assert.equal(legacySnap.data().hall.deposit, 100000);
  assert.equal('history' in legacySnap.data(), false);
  assert.equal('updatedBy' in legacySnap.data(), false);

  const pubSnap = await assertSucceeds(getDoc(doc(userDb('user_a'), 'settings', 'booking_categories_public')));
  assert.equal(pubSnap.data().hall.deposit, 100000);
  assert.equal(pubSnap.data().chalet.deposit, 50000);

  // Normal user cannot write either public or legacy or audit doc
  await assertFails(setDoc(doc(userDb('user_a'), 'settings', 'booking_categories_public'), {
    chalet: { name: 'شاليه', deposit: 1 },
  }));
  await assertFails(setDoc(doc(userDb('user_a'), 'settings', 'booking_categories'), {
    chalet: { name: 'شاليه', deposit: 1 },
  }));
  await assertFails(setDoc(doc(userDb('user_a'), 'settings', 'booking_categories_audit'), {
    updatedBy: 'user_a',
  }));

  // Admin CAN write clean public deposits to both public and legacy docs
  const cleanPayload = {
    chalet: { name: 'شاليه', deposit: 50000 },
    farm: { name: 'مزرعة', deposit: 50000 },
    hall: { name: 'قاعة', deposit: 100000 },
    other: { name: 'أخرى', deposit: 50000 },
  };
  await assertSucceeds(setDoc(doc(userDb('admin_1'), 'settings', 'booking_categories_public'), cleanPayload));
  await assertSucceeds(setDoc(doc(userDb('admin_1'), 'settings', 'booking_categories'), cleanPayload));
  await assertSucceeds(setDoc(doc(userDb('admin_1'), 'settings', 'booking_categories_audit'), {
    updatedBy: 'admin_1',
    history: [{ action: 'update_deposit_policy', actorUid: 'admin_1' }],
  }));

  // Admin CANNOT leak history or updatedBy into EITHER booking_categories_public OR booking_categories
  await assertFails(setDoc(doc(userDb('admin_1'), 'settings', 'booking_categories_public'), {
    ...cleanPayload,
    updatedBy: 'admin_1',
    history: [{ actorUid: 'admin_1' }],
  }));
  await assertFails(setDoc(doc(userDb('admin_1'), 'settings', 'booking_categories'), {
    ...cleanPayload,
    updatedBy: 'admin_1',
    history: [{ actorUid: 'admin_1' }],
  }));
});
