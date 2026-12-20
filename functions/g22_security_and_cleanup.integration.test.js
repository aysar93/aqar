'use strict';

const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');

const HOST = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8185';
const PROJECT = process.env.GCLOUD_PROJECT || 'demo-aqar';
if (!getApps().length) {
  initializeApp({ projectId: PROJECT });
}
const db = getFirestore();

const {
  _recordCampaignAnalyticsCore: recordAnalytics,
} = require('./campaign_functions');
const {
  _deleteUserAccountCore: deleteAccountCore,
  _sha256Hex: sha256Hex,
  _base64UrlId: base64UrlId,
} = require('./account_functions');

const BASE = `http://${HOST}/v1/projects/${PROJECT}/databases/(default)/documents`;

function jwt(uid) {
  const b64u = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${b64u({ alg: 'none', typ: 'JWT' })}.${b64u({
    iss: `https://securetoken.google.com/${PROJECT}`,
    aud: PROJECT,
    auth_time: now,
    user_id: uid,
    sub: uid,
    iat: now,
    exp: now + 3600,
    firebase: { sign_in_provider: 'password' },
  })}.`;
}

async function restReq(method, docPath, body, token) {
  const res = await fetch(`${BASE}/${docPath}`, {
    method,
    headers: {
      'content-type': 'application/json',
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  return { status: res.status, text: await res.text() };
}

before(async () => {
  await db.doc('users/g22_u1').set({ isAdmin: false, isBlocked: false, name: 'U1' });
  await db.doc('users/g22_u2').set({ isAdmin: false, isBlocked: false, name: 'U2' });
  await db.doc('users/g22_admin').set({ isAdmin: true, isBlocked: false, name: 'Admin' });
});

after(async () => {
  await db.terminate();
});

test('G22-B: firestore.rules blocks direct client counter manipulation & dedup/audit access', async () => {
  await db.doc('promo_campaigns/g22_camp_1').set({
    status: 'published',
    actionType: 'all_properties',
    title: 'حملة محمية',
    impressionsCount: 0,
    opensCount: 0,
    clicksCount: 0,
    submissionsCount: 0,
  });

  const tUser = jwt('g22_u1');
  const tAdmin = jwt('g22_admin');

  // Direct client increment MUST fail with 403
  const spoofClick = await restReq(
    'PATCH',
    'promo_campaigns/g22_camp_1?updateMask.fieldPaths=clicksCount',
    { fields: { clicksCount: { integerValue: '1' } } },
    tUser,
  );
  assert.equal(spoofClick.status, 403);

  // Admin can update campaign metadata
  const adminUpdate = await restReq(
    'PATCH',
    'promo_campaigns/g22_camp_1?updateMask.fieldPaths=title',
    { fields: { title: { stringValue: 'حملة محدثة' } } },
    tAdmin,
  );
  assert.equal(adminUpdate.status, 200);

  // Server-only dedup & audit collections blocked from user (and dedup blocked even from admin)
  await db.doc('promo_campaign_event_dedup/d1').set({ campaignId: 'g22_camp_1' });
  await db.doc('promo_campaign_audit_logs/a1').set({ campaignId: 'g22_camp_1', action: 'updated' });
  await db.doc('account_deletion_audit/ad1').set({ targetUid: 'g22_u1' });

  assert.equal((await restReq('GET', 'promo_campaign_event_dedup/d1', null, tAdmin)).status, 403);
  assert.equal((await restReq('GET', 'promo_campaign_audit_logs/a1', null, tUser)).status, 403);
  assert.equal((await restReq('GET', 'promo_campaign_audit_logs/a1', null, tAdmin)).status, 200);
  assert.equal((await restReq('GET', 'account_deletion_audit/ad1', null, tUser)).status, 403);
  assert.equal((await restReq('GET', 'account_deletion_audit/ad1', null, tAdmin)).status, 200);
});

test('G22-B: recordCampaignAnalytics enforces schedule, deduplicates concurrent bursts atomically, and guards join submissions', async () => {
  const nowMs = Date.now();
  await db.doc('promo_campaigns/g22_live').set({
    status: 'published',
    actionType: 'join_representative',
    title: 'حملة انضمام',
    impressionsCount: 0,
    opensCount: 0,
    clicksCount: 0,
    submissionsCount: 0,
  });
  await db.doc('promo_campaigns/g22_future').set({
    status: 'published',
    actionType: 'all_properties',
    startAt: Timestamp.fromMillis(nowMs + 3600 * 1000),
    impressionsCount: 0,
  });
  await db.doc('promo_campaigns/g22_expired').set({
    status: 'published',
    actionType: 'all_properties',
    endAt: Timestamp.fromMillis(nowMs - 1000),
    impressionsCount: 0,
  });

  // 1. Concurrent click burst from same user -> exactly +1 click!
  const burst = await Promise.all(
    Array.from({ length: 5 }, () =>
      recordAnalytics({
        uid: 'g22_u1',
        campaignId: 'g22_live',
        eventType: 'click',
        nowMs,
        firestore: db,
      }),
    ),
  );
  const counted = burst.filter((r) => r.counted === true);
  assert.equal(counted.length, 1);
  assert.equal((await db.doc('promo_campaigns/g22_live').get()).data().clicksCount, 1);

  // 2. Schedule & expiry enforcement
  const fut = await recordAnalytics({
    uid: 'g22_u1',
    campaignId: 'g22_future',
    eventType: 'impression',
    nowMs,
    firestore: db,
  });
  assert.equal(fut.counted, false);
  assert.equal(fut.reason, 'not_started');

  const exp = await recordAnalytics({
    uid: 'g22_u1',
    campaignId: 'g22_expired',
    eventType: 'impression',
    nowMs,
    firestore: db,
  });
  assert.equal(exp.counted, false);
  assert.equal(exp.reason, 'expired');

  // 3. Join submission requires representative_applications/{uid}
  await assert.rejects(
    recordAnalytics({
      uid: 'g22_u1',
      campaignId: 'g22_live',
      eventType: 'submission',
      nowMs,
      firestore: db,
    }),
    (e) => e.code === 'failed-precondition',
  );
  await db.doc('representative_applications/g22_u1').set({ uid: 'g22_u1', status: 'pending' });
  const sub1 = await recordAnalytics({
    uid: 'g22_u1',
    campaignId: 'g22_live',
    eventType: 'submission',
    nowMs,
    firestore: db,
  });
  assert.equal(sub1.counted, true);
  // Duplicate submission ignored
  const sub2 = await recordAnalytics({
    uid: 'g22_u1',
    campaignId: 'g22_live',
    eventType: 'submission',
    nowMs,
    firestore: db,
  });
  assert.equal(sub2.duplicate, true);
  assert.equal((await db.doc('promo_campaigns/g22_live').get()).data().submissionsCount, 1);
});

test('G22-D: deleteUserAccount cleans phone/email indexes safely without deleting other user indexes & supports retry', async () => {
  const uidA = 'g22_del_a';
  const uidB = 'g22_keep_b';
  const phoneA = '+9647801234567';
  const phoneB = '+9647809998877';
  const emailA = 'del.a@test.invalid';

  await db.doc(`users/${uidA}`).set({
    uid: uidA,
    name: 'User A',
    phone: phoneA,
    phoneNormalized: phoneA,
    email: emailA,
    isAdmin: false,
    isBlocked: false,
  });
  await db.doc(`users/${uidA}/favorites/fav1`).set({ propertyId: 'p1' });
  await db.doc(`users/${uidA}/blockedUsers/${uidB}`).set({ targetUid: uidB });
  await db.doc(`user_activity/${uidA}`).set({ lastSeen: Timestamp.now() });
  await db.doc(`reel_likes/${uidA}_r1`).set({ userId: uidA, reelId: 'r1' });

  // Phone/email login indexes for A (both sha256 and base64url)
  await db.doc(`phone_login_index/${sha256Hex(phoneA)}`).set({ uid: uidA, authEmail: 'phone-7801234567@login.aqar.invalid' });
  await db.doc(`phone_login_index/${base64UrlId(phoneA)}`).set({ uid: uidA, authEmail: 'phone-7801234567@login.aqar.invalid' });
  await db.doc(`email_login_index/${sha256Hex(emailA)}`).set({ uid: uidA, authEmail: emailA });

  // Index belonging to B (plus collision edge case where A doc maliciously references B's phone!)
  await db.doc(`users/${uidA}`).set({
    uid: uidA,
    phone: phoneB, // Even if A's doc mentions B's phone string, B's index MUST NOT be deleted!
    phoneNormalized: phoneA,
    email: emailA,
    isAdmin: false,
    isBlocked: false,
  });
  await db.doc(`phone_login_index/${sha256Hex(phoneB)}`).set({ uid: uidB, authEmail: 'phone-7809998877@login.aqar.invalid' });

  // Stranger cannot delete A
  await assert.rejects(
    deleteAccountCore({ actorUid: 'g22_u2', targetUid: uidA, firestore: db }),
    (e) => e.code === 'permission-denied',
  );

  // Stale auth_time rejected when requireRecentLogin is true without deleting users/{uidA}
  await assert.rejects(
    deleteAccountCore({
      actorUid: uidA,
      targetUid: uidA,
      authTimeSec: 1000,
      nowSec: 5000,
      requireRecentLogin: true,
      firestore: db,
    }),
    (e) => e.code === 'failed-precondition',
  );
  assert.equal((await db.doc(`users/${uidA}`).get()).exists, true);

  // Self-deletion succeeds & leaves B untouched
  let authDeletedCount = 0;
  const mockAuth = {
    getUser: async (uid) => ({ uid, email: emailA, phoneNumber: phoneA }),
    deleteUser: async () => { authDeletedCount++; },
  };
  const res = await deleteAccountCore({
    actorUid: uidA,
    targetUid: uidA,
    authTimeSec: 4900,
    nowSec: 5000,
    requireRecentLogin: true,
    firestore: db,
    authAdmin: mockAuth,
  });
  assert.equal(res.ok, true);
  assert.equal(authDeletedCount, 1);
  assert.equal((await db.doc(`users/${uidA}`).get()).exists, false);
  assert.equal((await db.doc(`users/${uidA}/favorites/fav1`).get()).exists, false);
  assert.equal((await db.doc(`phone_login_index/${sha256Hex(phoneA)}`).get()).exists, false);
  assert.equal((await db.doc(`phone_login_index/${base64UrlId(phoneA)}`).get()).exists, false);
  assert.equal((await db.doc(`email_login_index/${sha256Hex(emailA)}`).get()).exists, false);
  // B's index is completely safe!
  assert.equal((await db.doc(`phone_login_index/${sha256Hex(phoneB)}`).get()).exists, true);

  // Retry-safe (idempotent) if called again
  const retryRes = await deleteAccountCore({
    actorUid: 'g22_admin',
    targetUid: uidA,
    firestore: db,
    authAdmin: {
      getUser: async () => { const e = new Error('not found'); e.code = 'auth/user-not-found'; throw e; },
      deleteUser: async () => {},
    },
  });
  assert.equal(retryRes.ok, true);
});
