'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { getApps, initializeApp } = require('firebase-admin/app');
if (!getApps().length) {
  initializeApp({ projectId: 'demo-g157' });
}
const { _bookingFinanceBlock, _isSuperAdminUser } = require('./booking_functions');
const { _manageAdminRoleCore, _isSuperAdminActor } = require('./account_functions');

function makeMockFirestore(initialUsers = {}) {
  const users = new Map(Object.entries(initialUsers));
  const auditLogs = [];

  return {
    users,
    auditLogs,
    doc(path) {
      const id = path.replace(/^users\//, '');
      return {
        async get() {
          const data = users.get(id);
          return {
            exists: data !== undefined,
            id,
            data: () => (data ? { ...data } : undefined),
          };
        },
        async set(payload, opts) {
          const prev = opts?.merge ? users.get(id) || {} : {};
          users.set(id, { ...prev, ...payload });
        },
      };
    },
    collection(name) {
      if (name === 'admin_role_audit_logs') {
        return {
          async add(entry) {
            auditLogs.push(entry);
            return { id: `audit_${auditLogs.length}` };
          },
        };
      }
      if (name === 'users') {
        return {
          where(field, _op, value) {
            return {
              async get() {
                const docs = [];
                for (const [id, data] of users.entries()) {
                  if (data[field] === value) {
                    docs.push({ id, data: () => ({ ...data }) });
                  }
                }
                return { docs };
              },
            };
          },
        };
      }
      throw new Error(`Unexpected collection: ${name}`);
    },
  };
}

function makeMockAuthAdmin() {
  const claims = new Map();
  const revoked = [];
  return {
    claims,
    revoked,
    async getUser(uid) {
      return { uid, customClaims: claims.get(uid) || {} };
    },
    async setCustomUserClaims(uid, next) {
      claims.set(uid, { ...next });
    },
    async revokeRefreshTokens(uid) {
      revoked.push(uid);
    },
  };
}

test('G157 Item 3: Root Admin retains financial review authority even on personally owned venues; non-root owners & regular users remain blocked', () => {
  const booking = { ownerId: 'root1', customerId: 'cust1', venueId: 'v1' };

  const rootAdmin = { uid: 'root1', isAdmin: true, isSuperAdmin: true, isBlocked: false };
  assert.equal(_isSuperAdminUser(rootAdmin), true);
  assert.equal(_bookingFinanceBlock(rootAdmin, booking, false), null);
  assert.equal(_bookingFinanceBlock(rootAdmin, booking, true), null);

  // Root Admin reviewing another user's booking
  const otherBooking = { ownerId: 'owner2', customerId: 'cust2', venueId: 'v2' };
  assert.equal(_bookingFinanceBlock(rootAdmin, otherBooking, false), null);

  // Promoted (non-root) admin owning the venue is STILL blocked by SoD
  const promotedAdminOwner = { uid: 'owner2', isAdmin: true, isSuperAdmin: false, isBlocked: false };
  assert.equal(_isSuperAdminUser(promotedAdminOwner), false);
  assert.equal(_bookingFinanceBlock(promotedAdminOwner, otherBooking, false), 'reviewer_is_owner');

  // Regular venue owner cannot access administrative financial review
  const regularOwner = { uid: 'owner2', isAdmin: false, canReviewBookingPayments: false };
  assert.equal(_bookingFinanceBlock(regularOwner, otherBooking, false), 'admin_or_finance_required');

  // Regular user cannot access administrative financial review
  const regularUser = { uid: 'user99', isAdmin: false };
  assert.equal(_bookingFinanceBlock(regularUser, otherBooking, false), 'admin_or_finance_required');
});

test('G157 Item 15: Root Admin can revoke promoted admin, clears claims/tokens, writes audit log; protects Root Admin & blocks promoted/regular callers', async () => {
  const fs = makeMockFirestore({
    root1: { isAdmin: true, isSuperAdmin: true, isBlocked: false },
    promoted1: { isAdmin: true, isSuperAdmin: false, isBlocked: false },
    promoted2: { isAdmin: true, isSuperAdmin: false, isBlocked: false },
    user1: { isAdmin: false, isBlocked: false },
  });
  const auth = makeMockAuthAdmin();
  auth.claims.set('promoted1', { isAdmin: true, admin: true });

  assert.equal(_isSuperAdminActor(fs.users.get('root1'), {}), true);
  assert.equal(_isSuperAdminActor(fs.users.get('promoted1'), {}), false);

  // 1. Promoted admin CANNOT revoke Root Admin
  await assert.rejects(
    () =>
      _manageAdminRoleCore({
        actorUid: 'promoted1',
        targetUid: 'root1',
        action: 'revoke',
        firestore: fs,
        authAdmin: auth,
      }),
    (err) => err.code === 'permission-denied'
  );

  // 2. Promoted admin CANNOT revoke another promoted admin
  await assert.rejects(
    () =>
      _manageAdminRoleCore({
        actorUid: 'promoted1',
        targetUid: 'promoted2',
        action: 'revoke',
        firestore: fs,
        authAdmin: auth,
      }),
    (err) => err.code === 'permission-denied'
  );

  // 3. Regular user CANNOT promote themselves
  await assert.rejects(
    () =>
      _manageAdminRoleCore({
        actorUid: 'user1',
        targetUid: 'user1',
        action: 'promote',
        firestore: fs,
        authAdmin: auth,
      }),
    (err) => err.code === 'permission-denied'
  );

  // 4. Root Admin CANNOT self-demote (protects last Root Admin)
  await assert.rejects(
    () =>
      _manageAdminRoleCore({
        actorUid: 'root1',
        targetUid: 'root1',
        action: 'revoke',
        firestore: fs,
        authAdmin: auth,
      }),
    (err) => err.code === 'failed-precondition'
  );

  // 5. Root Admin revokes promoted1 -> succeeds, clears claims, revokes refresh tokens, writes audit log
  const res = await _manageAdminRoleCore({
    actorUid: 'root1',
    targetUid: 'promoted1',
    action: 'revoke',
    firestore: fs,
    authAdmin: auth,
  });
  assert.equal(res.ok, true);
  assert.equal(res.isAdmin, false);
  assert.equal(res.revoked, true);
  assert.equal(fs.users.get('promoted1').isAdmin, false);
  assert.equal(fs.users.get('promoted1').isSuperAdmin, false);
  assert.equal(auth.claims.get('promoted1').isAdmin, undefined);
  assert.equal(auth.claims.get('promoted1').admin, undefined);
  assert.deepEqual(auth.revoked, ['promoted1']);
  assert.ok(fs.auditLogs.some((l) => l.actorUid === 'root1' && l.targetUid === 'promoted1' && l.result === 'success'));
});
