'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { _cores } = require('./property_publish_limits_functions');

const PROJECT_ID = process.env.GCLOUD_PROJECT || 'aqar-bookings-test-20261009';
const FS_HOST = process.env.FIRESTORE_EMULATOR_HOST;
const AUTH_HOST = process.env.FIREBASE_AUTH_EMULATOR_HOST;

if (!FS_HOST || !AUTH_HOST) {
  throw new Error(`Emulators required: FS=${FS_HOST}, AUTH=${AUTH_HOST}`);
}

if (!getApps().length) {
  initializeApp({ projectId: PROJECT_ID });
}
const db = getFirestore();

async function getIdToken(email) {
  const r = await fetch(
    `http://${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password: 'Password123!', returnSecureToken: true }),
    }
  );
  const d = await r.json();
  if (!r.ok) throw new Error(`Auth signup failed: ${JSON.stringify(d)}`);
  return { uid: d.localId, token: d.idToken };
}

async function fsRest(token, method, docPath, fields) {
  const url = `http://${FS_HOST}/v1/projects/${PROJECT_ID}/databases/(default)/documents/${docPath}`;
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = `Bearer ${token}`;
  const init = { method, headers };
  if (fields) init.body = JSON.stringify({ fields });
  const res = await fetch(url, init);
  return { status: res.status, text: await res.text() };
}

const fakeReq = (uid, data) => ({ auth: { uid }, data });

test('G72 — Property Publish Limits: Concurrency, Idempotency, Delete-Bypass, Office Exemption, Baghdad Rollover & Rules', async () => {
  const adminU = await getIdToken('g72_admin@test.local');
  const regU = await getIdToken('g72_regular@test.local');
  const customU = await getIdToken('g72_custom@test.local');
  const officeU = await getIdToken('g72_office@test.local');
  const spooferU = await getIdToken('g72_spoofer@test.local');

  await Promise.all([
    db.doc(`users/${adminU.uid}`).set({ isAdmin: true, isBlocked: false, accountType: 'user', accountMode: 'user' }),
    db.doc(`users/${regU.uid}`).set({ isAdmin: false, isBlocked: false, accountType: 'user', accountMode: 'user' }),
    db.doc(`users/${customU.uid}`).set({ isAdmin: false, isBlocked: false, accountType: 'user', accountMode: 'user' }),
    db.doc(`users/${officeU.uid}`).set({ isAdmin: false, isBlocked: false, accountType: 'office', accountMode: 'office', activeOfficeId: 'off_active_1' }),
    db.doc(`users/${spooferU.uid}`).set({ isAdmin: false, isBlocked: false, accountType: 'user', accountMode: 'office', activeOfficeId: 'off_active_1' }),
    db.doc('offices/off_active_1').set({ ownerId: officeU.uid, status: 'active', isVerified: true, name: 'مكتب الأنبار' }),
    db.doc('settings/properties').set({ lastNumber: 100 }),
  ]);

  // 1. Unauthorized user cannot update global policy
  await assert.rejects(
    _cores.adminUpdateGlobalPublishLimitCore(fakeReq(regU.uid, { enabled: true, dailyLimit: 5 }), { db }),
    (err) => err.code === 'permission-denied',
  );

  // 2. Admin sets global daily limit = 1 (Asia/Baghdad day 2026-12-23 20:50 UTC == 23:50+03)
  const day1Ms = Date.parse('2026-12-23T20:50:00.000Z');
  const day2Ms = Date.parse('2026-12-23T21:05:00.000Z'); // 00:05+03 next day!
  await _cores.adminUpdateGlobalPublishLimitCore(
    fakeReq(adminU.uid, { enabled: true, dailyLimit: 1, activeLimit: null }),
    { db },
  );

  // 3. 5 CONCURRENT parallel publishes for regular user with dailyLimit=1 -> STRICTLY 1 succeeds, 4 rejected!
  const burstResults = await Promise.allSettled(
    [1, 2, 3, 4, 5].map((i) =>
      _cores.publishPropertyWithLimitCore(
        fakeReq(regU.uid, {
          idempotencyKey: `burst_${i}`,
          propertyData: { title: `عقار ${i}`, price: 100000000 },
        }),
        { db, nowMs: day1Ms },
      )
    )
  );
  const succeeded = burstResults.filter((r) => r.status === 'fulfilled');
  const rejected = burstResults.filter((r) => r.status === 'rejected');
  assert.equal(succeeded.length, 1, `Expected strictly 1 succeeded publish in concurrent burst, got ${succeeded.length}`);
  assert.equal(rejected.length, 4, `Expected strictly 4 rejected publishes in concurrent burst, got ${rejected.length}`);
  assert.ok(rejected.every((r) => r.reason.code === 'resource-exhausted'));

  const firstPropId = succeeded[0].value.propertyId;
  const firstIdemKey = succeeded[0].value.idempotentReplay === false
    ? burstResults.findIndex((r) => r.status === 'fulfilled') + 1
    : 1;

  // 4. Idempotent replay returns same property without incrementing counter
  const replay = await _cores.publishPropertyWithLimitCore(
    fakeReq(regU.uid, {
      idempotencyKey: `burst_${firstIdemKey}`,
      propertyData: { title: 'Replay', price: 100000000 },
    }),
    { db, nowMs: day1Ms },
  );
  assert.equal(replay.idempotentReplay, true);
  assert.equal(replay.propertyId, firstPropId);

  // 5. Delete-and-republish bypass MUST fail (monotonic server daily counter)
  await db.doc(`properties/${firstPropId}`).delete();
  await assert.rejects(
    _cores.publishPropertyWithLimitCore(
      fakeReq(regU.uid, { idempotencyKey: 'after_delete', propertyData: { title: 'Bypass Attempt' } }),
      { db, nowMs: day1Ms },
    ),
    (err) => err.code === 'resource-exhausted',
  );

  // 6. Next Asia/Baghdad day rollover (00:05+03) allows publishing again!
  const nextDayRes = await _cores.publishPropertyWithLimitCore(
    fakeReq(regU.uid, { idempotencyKey: 'day2_ok', propertyData: { title: 'Day 2 Property' } }),
    { db, nowMs: day2Ms },
  );
  assert.equal(nextDayRes.ok, true);
  assert.equal(nextDayRes.dailyUsedCount, 1);

  // 7. Custom user override (3/day) overrides global (1/day)
  await _cores.adminSetUserPublishLimitCore(
    fakeReq(adminU.uid, { targetUid: customU.uid, unlimited: false, dailyLimit: 3, note: 'VIP user' }),
    { db },
  );
  for (let i = 1; i <= 3; i++) {
    const r = await _cores.publishPropertyWithLimitCore(
      fakeReq(customU.uid, { idempotencyKey: `cust_${i}`, propertyData: { title: `Custom ${i}` } }),
      { db, nowMs: day1Ms },
    );
    assert.equal(r.ok, true);
  }
  await assert.rejects(
    _cores.publishPropertyWithLimitCore(
      fakeReq(customU.uid, { idempotencyKey: 'cust_4', propertyData: { title: 'Custom 4' } }),
      { db, nowMs: day1Ms },
    ),
    (err) => err.code === 'resource-exhausted',
  );

  // 8. Verified active OFFICE account is 100% exempt (publishes 5 properties easily with global=1)
  for (let i = 1; i <= 5; i++) {
    const r = await _cores.publishPropertyWithLimitCore(
      fakeReq(officeU.uid, { idempotencyKey: `off_${i}`, propertyData: { title: `Office ${i}` } }),
      { db, nowMs: day1Ms },
    );
    assert.equal(r.ok, true);
    assert.equal(r.isOfficeExempt, true);
    assert.equal(r.status, 'approved');
  }

  // 9. Spoofer claiming foreign activeOfficeId & isOfficeProperty=true is NOT exempt!
  const spoof1 = await _cores.publishPropertyWithLimitCore(
    fakeReq(spooferU.uid, {
      idempotencyKey: 'spoof_1',
      propertyData: { title: 'Spoof 1', isOfficeProperty: true, officeId: 'off_active_1' },
    }),
    { db, nowMs: day1Ms },
  );
  assert.equal(spoof1.isOfficeExempt, false);
  assert.equal(spoof1.status, 'pending');
  await assert.rejects(
    _cores.publishPropertyWithLimitCore(
      fakeReq(spooferU.uid, {
        idempotencyKey: 'spoof_2',
        propertyData: { title: 'Spoof 2', isOfficeProperty: true, officeId: 'off_active_1' },
      }),
      { db, nowMs: day1Ms },
    ),
    (err) => err.code === 'resource-exhausted',
  );

  // 10. Firestore Rules: client cannot tamper with settings, user overrides, counters, or audit logs
  assert.equal((await fsRest(regU.token, 'PATCH', 'settings/property_publish_limits', { enabled: { booleanValue: false } })).status, 403);
  assert.equal((await fsRest(regU.token, 'PATCH', `property_publish_user_limits/${regU.uid}`, { unlimited: { booleanValue: true } })).status, 403);
  assert.equal((await fsRest(regU.token, 'PATCH', `property_publish_counters/${regU.uid}_2026-12-23`, { count: { integerValue: '0' } })).status, 403);
  assert.equal((await fsRest(regU.token, 'GET', 'property_publish_limit_audit_logs')).status, 403);
  assert.equal((await fsRest(regU.token, 'GET', `property_publish_user_limits/${customU.uid}`)).status, 403);
  assert.equal((await fsRest(adminU.token, 'GET', 'settings/property_publish_limits')).status, 200);
  assert.equal((await fsRest(customU.token, 'GET', `property_publish_user_limits/${customU.uid}`)).status, 200);

  console.log('G72_PUBLISH_LIMITS_EMULATOR_MATRIX=ALL_PASSED (10/10 scenarios)');
});
