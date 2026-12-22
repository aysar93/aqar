const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { initializeApp, deleteApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  throw new Error('FIRESTORE_EMULATOR_HOST must be set (run under firebase emulators:exec)');
}

const PROJECT_ID = process.env.GCLOUD_PROJECT || 'demo-aqar';
const LOCKDOWN_PROJECT_ID = 'demo-aqar-g474-lockdown';
const TEST_HMAC_SECRET = 'g47_4_test_hmac_secret_key_min_32_chars_0123456789';
process.env.IDENTITY_HASH_HMAC_KEY = TEST_HMAC_SECRET;

const fnIndex = require('./index');
const { _completeFederatedSignInCore, _deleteUserAccountCore } = require('./account_functions');
const { sha256Hex } = require('./identity_policy');

const db = getFirestore();
const RUN_ID = `g474_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`;

function base64UrlId(value) {
  return Buffer.from(String(value || '').trim().toLowerCase(), 'utf8')
    .toString('base64url')
    .replace(/=+$/g, '');
}

function fakeJwt(uid, claims = {}) {
  const b64 = (obj) => Buffer.from(JSON.stringify(obj)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    aud: LOCKDOWN_PROJECT_ID,
    iss: `https://securetoken.google.com/${LOCKDOWN_PROJECT_ID}`,
    sub: uid,
    user_id: uid,
    iat: now,
    exp: now + 3600,
    ...claims,
  })}.`;
}

async function fsRequest(projectId, method, docPath, uid, body = null) {
  const host = process.env.FIRESTORE_EMULATOR_HOST;
  const url = `http://${host}/v1/projects/${projectId}/databases/(default)/documents/${docPath}`;
  const headers = { 'Content-Type': 'application/json' };
  if (uid) headers.Authorization = `Bearer ${fakeJwt(uid)}`;
  const res = await fetch(url, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  return { status: res.status, text };
}

async function loadLockedDownRulesOnIsolatedProject() {
  const rulesPath = path.resolve(__dirname, '..', 'firestore.rules');
  const rawRules = fs.readFileSync(rulesPath, 'utf8');
  // Replace allow get: if true ONLY inside phone_login_index and email_login_index blocks
  const lockedRules = rawRules
    .replace(
      /(match \/phone_login_index\/\{document=\*\*\} \{\s*allow get: if )true(;)/,
      '$1false$2',
    )
    .replace(
      /(match \/email_login_index\/\{document=\*\*\} \{\s*allow get: if )true(;)/,
      '$1false$2',
    );
  assert.notEqual(lockedRules, rawRules, 'Locked rules transformation must update login index blocks');

  const host = process.env.FIRESTORE_EMULATOR_HOST;
  const url = `http://${host}/emulator/v1/projects/${LOCKDOWN_PROJECT_ID}:securityRules`;
  const res = await fetch(url, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      rules: {
        files: [{ name: 'firestore.rules', content: lockedRules }],
      },
    }),
  });
  const text = await res.text();
  assert.equal(res.status, 200, `Failed to load locked-down rules on isolated project: ${res.status} ${text}`);
}

function createMockAuthAdmin(initialUsers = {}) {
  const users = new Map();
  for (const [uid, rec] of Object.entries(initialUsers)) {
    users.set(uid, { uid, disabled: false, ...rec });
  }
  return {
    users,
    async getUser(uid) {
      if (!users.has(uid)) {
        const err = new Error('User not found');
        err.code = 'auth/user-not-found';
        throw err;
      }
      return users.get(uid);
    },
    async getUserByEmail(email) {
      const target = String(email || '').trim().toLowerCase();
      for (const rec of users.values()) {
        if (String(rec.email || '').trim().toLowerCase() === target) {
          return rec;
        }
      }
      const err = new Error('User not found');
      err.code = 'auth/user-not-found';
      throw err;
    },
    async createUser(payload) {
      const target = String(payload.email || '').trim().toLowerCase();
      for (const rec of users.values()) {
        if (String(rec.email || '').trim().toLowerCase() === target) {
          const err = new Error('Email already exists');
          err.code = 'auth/email-already-exists';
          throw err;
        }
      }
      const uid = payload.uid || `${RUN_ID}_u_${crypto.randomBytes(4).toString('hex')}`;
      const record = {
        uid,
        email: payload.email,
        displayName: payload.displayName || '',
        disabled: Boolean(payload.disabled),
        metadata: { creationTime: new Date().toISOString() },
        providerData: [{ providerId: 'password', email: payload.email }],
      };
      users.set(uid, record);
      return record;
    },
    async deleteUser(uid) {
      users.delete(uid);
    },
    async revokeRefreshTokens() {},
  };
}

test('G47.4-Rules: target locked-down rules deny unauth/auth get, list, create, update, delete on both indexes while Admin SDK succeeds', async () => {
  await loadLockedDownRulesOnIsolatedProject();

  const lockdownApp = initializeApp({ projectId: LOCKDOWN_PROJECT_ID }, `${RUN_ID}_lockdown`);
  const lockdownDb = getFirestore(lockdownApp);

  try {
    const phone = '+9647804740001';
    const email = `${RUN_ID}_lock@aqar.test`;
    const phoneDocId = sha256Hex(phone);
    const emailDocId = sha256Hex(email);
    const authUserUid = `${RUN_ID}_authed_client`;

    // Seed via Admin SDK (must succeed under locked-down rules)
    await lockdownDb.doc(`phone_login_index/${phoneDocId}`).set({
      uid: authUserUid,
      authEmail: 'phone-9647804740001@login.aqar.invalid',
      phone,
      status: 'active',
    });
    await lockdownDb.doc(`email_login_index/${emailDocId}`).set({
      uid: authUserUid,
      authEmail: 'phone-9647804740001@login.aqar.invalid',
      email,
      status: 'active',
    });

    // Unauthenticated & Authenticated GET on both collections => DENIED (403)
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'GET', `phone_login_index/${phoneDocId}`, null)).status, 403);
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'GET', `phone_login_index/${phoneDocId}`, authUserUid)).status, 403);
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'GET', `email_login_index/${emailDocId}`, null)).status, 403);
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'GET', `email_login_index/${emailDocId}`, authUserUid)).status, 403);

    // LIST on both collections => DENIED (403)
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'GET', 'phone_login_index', null)).status, 403);
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'GET', 'phone_login_index', authUserUid)).status, 403);
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'GET', 'email_login_index', null)).status, 403);
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'GET', 'email_login_index', authUserUid)).status, 403);

    // CREATE / UPDATE / DELETE on both collections from client => DENIED (403)
    const fakeDoc = { fields: { uid: { stringValue: authUserUid }, authEmail: { stringValue: 'x@y.z' } } };
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'POST', 'phone_login_index?documentId=new_p', authUserUid, fakeDoc)).status, 403);
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'PATCH', `phone_login_index/${phoneDocId}`, authUserUid, fakeDoc)).status, 403);
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'DELETE', `phone_login_index/${phoneDocId}`, authUserUid)).status, 403);

    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'POST', 'email_login_index?documentId=new_e', authUserUid, fakeDoc)).status, 403);
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'PATCH', `email_login_index/${emailDocId}`, authUserUid, fakeDoc)).status, 403);
    assert.equal((await fsRequest(LOCKDOWN_PROJECT_ID, 'DELETE', `email_login_index/${emailDocId}`, authUserUid)).status, 403);

    // Current firestore.rules on demo-aqar still blocks list & all client writes
    assert.equal((await fsRequest(PROJECT_ID, 'GET', 'phone_login_index', null)).status, 403);
    assert.equal((await fsRequest(PROJECT_ID, 'GET', 'email_login_index', null)).status, 403);
    assert.equal((await fsRequest(PROJECT_ID, 'POST', 'phone_login_index?documentId=cur_p', authUserUid, fakeDoc)).status, 403);
    assert.equal((await fsRequest(PROJECT_ID, 'POST', 'email_login_index?documentId=cur_e', authUserUid, fakeDoc)).status, 403);

    // Admin SDK continues reading/writing seamlessly
    assert.equal((await lockdownDb.doc(`phone_login_index/${phoneDocId}`).get()).exists, true);
    assert.equal((await lockdownDb.doc(`email_login_index/${emailDocId}`).get()).exists, true);
  } finally {
    await deleteApp(lockdownApp);
  }
});

test('G47.4-Login: legacy phone/email accounts, new password accounts, OTP/Google/Apple federated flows & duplicate prevention', async () => {
  const authAdmin = createMockAuthAdmin();

  // 1. Legacy phone account with ONLY base64Url index (no status field) mapped to legacy gmail
  const legacyPhoneUid = `${RUN_ID}_legacy_phone`;
  const legacyPhone = '+9647804740011';
  const legacyPhoneEmail = `${RUN_ID}_legacy_gmail@gmail.com`;
  authAdmin.users.set(legacyPhoneUid, { uid: legacyPhoneUid, email: legacyPhoneEmail, disabled: false });
  await db.doc(`users/${legacyPhoneUid}`).set({
    uid: legacyPhoneUid,
    name: 'Legacy Phone User',
    phone: '07804740011',
    email: legacyPhoneEmail,
    authEmail: legacyPhoneEmail,
    isBlocked: false,
  });
  await db.doc(`phone_login_index/${base64UrlId(legacyPhone)}`).set({
    uid: legacyPhoneUid,
    authEmail: legacyPhoneEmail,
    normalizedValue: legacyPhone,
  });

  const legacyPhoneRes = await fnIndex._resolvePhoneLoginCore(
    { data: { phone: '07804740011' }, rawRequest: { ip: '10.1.0.1' } },
    { firestore: db, authAdmin, skipRateLimit: true },
  );
  assert.equal(legacyPhoneRes.authEmail, legacyPhoneEmail);
  assert.equal((await db.doc(`phone_login_index/${sha256Hex(legacyPhone)}`).get()).exists, true, 'Legacy phone index must backfill sha256 doc');

  // 2. Legacy phone account with NO index doc at all (users collection fallback)
  const legacyUsersOnlyUid = `${RUN_ID}_legacy_users_only`;
  const legacyUsersOnlyPhone = '+9647804740012';
  const legacyUsersOnlyEmail = `${RUN_ID}_users_only@gmail.com`;
  authAdmin.users.set(legacyUsersOnlyUid, { uid: legacyUsersOnlyUid, email: legacyUsersOnlyEmail, disabled: false });
  await db.doc(`users/${legacyUsersOnlyUid}`).set({
    uid: legacyUsersOnlyUid,
    name: 'Legacy Users Only',
    phone: '07804740012',
    isBlocked: false,
  });

  const legacyUsersOnlyRes = await fnIndex._resolvePhoneLoginCore(
    { data: { phone: '009647804740012' }, rawRequest: { ip: '10.1.0.2' } },
    { firestore: db, authAdmin, skipRateLimit: true },
  );
  assert.equal(legacyUsersOnlyRes.authEmail, legacyUsersOnlyEmail);
  assert.equal((await db.doc(`phone_login_index/${sha256Hex(legacyUsersOnlyPhone)}`).get()).exists, true);

  // 3. Legacy email account (base64Url index without status) mapping contact email -> synthetic phone email
  const legacyEmailUid = `${RUN_ID}_legacy_email`;
  const legacyContactEmail = `${RUN_ID}_contact@aqar.test`;
  const legacySynthEmail = 'phone-9647804740013@login.aqar.invalid';
  authAdmin.users.set(legacyEmailUid, { uid: legacyEmailUid, email: legacySynthEmail, disabled: false });
  await db.doc(`users/${legacyEmailUid}`).set({
    uid: legacyEmailUid,
    name: 'Legacy Email User',
    email: legacyContactEmail,
    authEmail: legacySynthEmail,
    isBlocked: false,
  });
  await db.doc(`email_login_index/${base64UrlId(legacyContactEmail)}`).set({
    uid: legacyEmailUid,
    authEmail: legacySynthEmail,
    normalizedValue: legacyContactEmail,
  });

  const legacyEmailRes = await fnIndex._resolveEmailLoginCore(
    { data: { email: `  ${legacyContactEmail.toUpperCase()}  ` }, rawRequest: { ip: '10.1.0.3' } },
    { firestore: db, authAdmin, skipRateLimit: true },
  );
  assert.equal(legacyEmailRes.authEmail, legacySynthEmail);
  assert.equal((await db.doc(`email_login_index/${sha256Hex(legacyContactEmail)}`).get()).exists, true);

  // 4. New password account creation + phone/email resolution + duplicate prevention
  const newPhone = '+9647804740014';
  const newEmail = `${RUN_ID}_newpwd@aqar.test`;
  const created = await fnIndex._createPasswordAccountCore(
    {
      data: { name: 'مستخدم جديد', phone: '07804740014', email: newEmail, password: 'Password123' },
      rawRequest: { ip: '10.1.0.4' },
    },
    { firestore: db, authAdmin, hmacSecret: TEST_HMAC_SECRET, skipRateLimit: true },
  );
  assert.equal(created.authEmail, 'phone-9647804740014@login.aqar.invalid');

  // Duplicate registration must fail with already-exists
  await assert.rejects(
    () =>
      fnIndex._createPasswordAccountCore(
        {
          data: { name: 'مكرر', phone: '+9647804740014', email: '', password: 'Password123' },
          rawRequest: { ip: '10.1.0.4' },
        },
        { firestore: db, authAdmin, hmacSecret: TEST_HMAC_SECRET, skipRateLimit: true },
      ),
    (err) => err.code === 'already-exists',
  );

  // Resolve newly created account by both phone & email
  const resolvedNewPhone = await fnIndex._resolvePhoneLoginCore(
    { data: { phone: newPhone }, rawRequest: { ip: '10.1.0.4' } },
    { firestore: db, authAdmin, skipRateLimit: true },
  );
  assert.equal(resolvedNewPhone.authEmail, created.authEmail);
  const resolvedNewEmail = await fnIndex._resolveEmailLoginCore(
    { data: { email: newEmail }, rawRequest: { ip: '10.1.0.4' } },
    { firestore: db, authAdmin, skipRateLimit: true },
  );
  assert.equal(resolvedNewEmail.authEmail, created.authEmail);

  // 5. Federated sign-in flows: Google, Apple, and OTP (with idempotent re-login = no duplicate)
  for (const flow of [
    { kind: 'google', uid: `${RUN_ID}_google`, providerId: 'google.com', email: `${RUN_ID}_g@gmail.com`, phoneNumber: '' },
    { kind: 'apple', uid: `${RUN_ID}_apple`, providerId: 'apple.com', email: `${RUN_ID}_a@privaterelay.appleid.com`, phoneNumber: '' },
    { kind: 'otp', uid: `${RUN_ID}_otp`, providerId: 'phone', email: '', phoneNumber: '+9647804740019' },
  ]) {
    authAdmin.users.set(flow.uid, {
      uid: flow.uid,
      email: flow.email || undefined,
      phoneNumber: flow.phoneNumber || undefined,
      displayName: `User ${flow.kind}`,
      disabled: false,
      metadata: { creationTime: new Date().toISOString() },
      providerData: [{ providerId: flow.providerId, email: flow.email || undefined, phoneNumber: flow.phoneNumber || undefined }],
    });
    const opts = {
      actorUid: flow.uid,
      tokenClaims: {
        email: flow.email || undefined,
        phone_number: flow.phoneNumber || undefined,
        firebase: { sign_in_provider: flow.providerId },
      },
      firestore: db,
      authAdmin,
      hmacSecret: TEST_HMAC_SECRET,
    };
    const first = await _completeFederatedSignInCore(opts);
    const second = await _completeFederatedSignInCore(opts);
    assert.equal(first.ok, true);
    assert.equal(second.ok, true);
    assert.equal(first.isNewUser, true);
    assert.equal(second.isNewUser, false);
    const uSnap = await db.doc(`users/${flow.uid}`).get();
    assert.equal(uSnap.exists, true);
    if (flow.phoneNumber) {
      const idx = await db.doc(`phone_login_index/${sha256Hex(flow.phoneNumber)}`).get();
      assert.equal(idx.exists, true);
      assert.equal(idx.data().uid, flow.uid);
    }
    if (flow.email) {
      const idx = await db.doc(`email_login_index/${sha256Hex(flow.email)}`).get();
      assert.equal(idx.exists, true);
      assert.equal(idx.data().uid, flow.uid);
    }
  }
});

test('G47.4-Protection: anti-enumeration, restricted accounts concealment, format-normalized rate limiting & concurrency', async () => {
  const authAdmin = createMockAuthAdmin();
  const nowMs = Date.now();

  // 1. Non-existent phone & email return deterministic fallback (HTTP 200, zero UID/PII/status)
  const missingPhoneRes = await fnIndex._resolvePhoneLoginCore(
    { data: { phone: '07809998877' }, rawRequest: { ip: '10.2.0.1' } },
    { firestore: db, authAdmin, skipRateLimit: true },
  );
  assert.deepEqual(missingPhoneRes, { authEmail: 'phone-9647809998877@login.aqar.invalid' });
  assert.equal('uid' in missingPhoneRes, false);

  const missingEmailRes = await fnIndex._resolveEmailLoginCore(
    { data: { email: 'Nobody@Example.Test' }, rawRequest: { ip: '10.2.0.1' } },
    { firestore: db, authAdmin, skipRateLimit: true },
  );
  assert.deepEqual(missingEmailRes, { authEmail: 'nobody@example.test' });
  assert.equal('uid' in missingEmailRes, false);

  // 2. Restricted accounts (blocked, disabled, temp-blocked, under_review) do NOT leak mapped private authEmail
  const restrictedCases = [
    { tag: 'blocked', phone: '+9647804740021', data: { isBlocked: true } },
    { tag: 'disabled', phone: '+9647804740022', data: { disabled: true } },
    { tag: 'temp_blocked', phone: '+9647804740023', data: { isBlocked: false, blockedUntilMs: nowMs + 3600_000 } },
    { tag: 'under_review', phone: '+9647804740024', data: { isBlocked: false, accountStatus: 'under_review' } },
  ];
  for (const c of restrictedCases) {
    const uid = `${RUN_ID}_${c.tag}`;
    const secretPrivateEmail = `${uid}_private_gmail@gmail.com`;
    authAdmin.users.set(uid, { uid, email: secretPrivateEmail, disabled: c.tag === 'disabled' });
    await db.doc(`users/${uid}`).set({ uid, name: c.tag, ...c.data });
    await db.doc(`phone_login_index/${sha256Hex(c.phone)}`).set({
      uid,
      authEmail: secretPrivateEmail,
      phone: c.phone,
      status: 'active',
    });

    const res = await fnIndex._resolvePhoneLoginCore(
      { data: { phone: c.phone }, rawRequest: { ip: '10.2.0.2' } },
      { firestore: db, authAdmin, skipRateLimit: true, nowMs },
    );
    assert.equal(
      res.authEmail,
      `phone-${c.phone.slice(1)}@login.aqar.invalid`,
      `Restricted (${c.tag}) account must NOT leak private mapped authEmail`,
    );
  }

  // 3. Rate Limiting cannot be bypassed by rotating phone formatting OR IPs
  const phoneVariants = [
    '07804740055',
    '+9647804740055',
    '009647804740055',
    '9647804740055',
    '٠٧٨٠٤٧٤٠٠٥٥',
    '+964 780 474 0055',
  ];
  for (let i = 0; i < 6; i += 1) {
    const res = await fnIndex._resolvePhoneLoginCore(
      { data: { phone: phoneVariants[i % phoneVariants.length] }, rawRequest: { ip: `10.9.0.${i + 1}` } },
      { firestore: db, authAdmin, maxAttempts: 6, nowMs },
    );
    assert.equal(res.authEmail, 'phone-9647804740055@login.aqar.invalid');
  }
  // 7th attempt with a DIFFERENT IP and DIFFERENT formatting must hit resource-exhausted!
  await assert.rejects(
    () =>
      fnIndex._resolvePhoneLoginCore(
        { data: { phone: '00964 780-474-0055' }, rawRequest: { ip: '10.9.9.99' } },
        { firestore: db, authAdmin, maxAttempts: 6, nowMs },
      ),
    (err) => err.code === 'resource-exhausted',
  );

  // 4. Rate Limiting cannot be bypassed by rotating email casing/whitespace OR IPs
  const emailVariants = [
    `${RUN_ID}_rl@aqar.test`,
    `  ${RUN_ID}_RL@AQAR.TEST `,
    `${RUN_ID}_Rl@aqar.TEST`,
  ];
  for (let i = 0; i < 3; i += 1) {
    await fnIndex._resolveEmailLoginCore(
      { data: { email: emailVariants[i] }, rawRequest: { ip: `10.8.0.${i + 1}` } },
      { firestore: db, authAdmin, maxAttempts: 3, nowMs },
    );
  }
  await assert.rejects(
    () =>
      fnIndex._resolveEmailLoginCore(
        { data: { email: `${RUN_ID}_rl@AQAR.test` }, rawRequest: { ip: '10.8.8.88' } },
        { firestore: db, authAdmin, maxAttempts: 3, nowMs },
      ),
    (err) => err.code === 'resource-exhausted',
  );

  // 5. Concurrent attempts respect transactional rate limit cap
  const concurrentPhone = '+9647804740066';
  const results = await Promise.allSettled(
    Array.from({ length: 8 }, (_, idx) =>
      fnIndex._resolvePhoneLoginCore(
        { data: { phone: concurrentPhone }, rawRequest: { ip: `10.7.0.${idx + 1}` } },
        { firestore: db, authAdmin, maxAttempts: 5, nowMs },
      ),
    ),
  );
  const fulfilled = results.filter((r) => r.status === 'fulfilled').length;
  const exhausted = results.filter((r) => r.status === 'rejected' && r.reason?.code === 'resource-exhausted').length;
  assert.equal(fulfilled, 5, 'Exactly 5 concurrent attempts should pass when maxAttempts=5');
  assert.equal(exhausted, 3, 'Remaining 3 concurrent attempts must fail with resource-exhausted');
});
