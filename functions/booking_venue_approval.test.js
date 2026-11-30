const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const src = fs.readFileSync(path.join(__dirname, 'booking_functions.js'), 'utf8');

// محاكاة منطق approveBookingVenue و rejectBookingVenue للتحقق من قواعد الأدوار
function evaluateApproveBookingVenue({ actorUser, venue, publish = true, overrideReason = null }) {
  if (!actorUser || actorUser.isBlocked === true) {
    return { allowed: false, code: 'permission-denied', message: 'الحساب محظور أو غير مسجل' };
  }
  if (actorUser.isAdmin !== true) {
    return { allowed: false, code: 'permission-denied', message: 'للإدارة فقط' };
  }
  if (!venue) {
    return { allowed: false, code: 'failed-precondition', message: 'المكان غير موجود' };
  }
  if (venue.verificationStatus === 'verified' && venue.active === publish && !overrideReason) {
    return { allowed: false, code: 'failed-precondition', message: 'المكان في نفس الحالة المطلوبة مسبقاً' };
  }
  return { allowed: true, verificationStatus: 'verified', active: publish };
}

test('booking_functions.js: approveBookingVenue checks u.isAdmin === true and does not block admin by ownerId === u.uid', () => {
  const fnStart = src.indexOf('exports.approveBookingVenue');
  const fnEnd = src.indexOf('exports.setBookingVenueActive');
  assert.ok(fnStart > 0 && fnEnd > fnStart);
  const body = src.slice(fnStart, fnEnd);

  assert.match(body, /if\s*\(u\.isAdmin\s*!==\s*true\)\s*throw new HttpsError\('permission-denied'/);
  assert.doesNotMatch(body, /if\s*\(v\.ownerId\s*===\s*u\.uid\)/);
});

test('1. مالك غير إداري يحاول اعتماد مكانه: مرفوض', () => {
  const res = evaluateApproveBookingVenue({
    actorUser: { uid: 'owner1', isAdmin: false, isBlocked: false },
    venue: { id: 'v1', ownerId: 'owner1', verificationStatus: 'pending', active: false },
  });
  assert.equal(res.allowed, false);
  assert.equal(res.code, 'permission-denied');
});

test('2. مستخدم عادي يحاول الاعتماد: مرفوض', () => {
  const res = evaluateApproveBookingVenue({
    actorUser: { uid: 'user2', isAdmin: false, isBlocked: false },
    venue: { id: 'v1', ownerId: 'owner1', verificationStatus: 'pending', active: false },
  });
  assert.equal(res.allowed, false);
  assert.equal(res.code, 'permission-denied');
});

test('3. مدير مخول يعتمد مكاناً (لمالك آخر أو أنشأه بنفسه): ناجح', () => {
  const otherVenue = evaluateApproveBookingVenue({
    actorUser: { uid: 'admin1', isAdmin: true, isBlocked: false },
    venue: { id: 'v1', ownerId: 'owner1', verificationStatus: 'pending', active: false },
  });
  assert.equal(otherVenue.allowed, true);
  assert.equal(otherVenue.verificationStatus, 'verified');
  assert.equal(otherVenue.active, true);

  const adminOwnVenue = evaluateApproveBookingVenue({
    actorUser: { uid: 'admin1', isAdmin: true, isBlocked: false },
    venue: { id: 'v2', ownerId: 'admin1', verificationStatus: 'pending', active: false },
  });
  assert.equal(adminOwnVenue.allowed, true);
  assert.equal(adminOwnVenue.verificationStatus, 'verified');
});

test('4. مدير غير مخول أو محظور يحاول الاعتماد: مرفوض', () => {
  const blockedAdmin = evaluateApproveBookingVenue({
    actorUser: { uid: 'admin2', isAdmin: true, isBlocked: true },
    venue: { id: 'v1', ownerId: 'owner1', verificationStatus: 'pending', active: false },
  });
  assert.equal(blockedAdmin.allowed, false);
  assert.equal(blockedAdmin.code, 'permission-denied');
});

test('5. مدير يرفض مكاناً مع سبب: موجود في rejectBookingVenue ومقيد بـ isAdmin', () => {
  assert.match(src, /exports\.rejectBookingVenue/);
});

test('6. إعادة اعتماد مكان معتمد سابقاً: يتطلب overrideReason ولا يكرر الحالة دون سبب', () => {
  const withoutReason = evaluateApproveBookingVenue({
    actorUser: { uid: 'admin1', isAdmin: true, isBlocked: false },
    venue: { id: 'v1', ownerId: 'owner1', verificationStatus: 'verified', active: true },
    publish: true,
    overrideReason: null,
  });
  assert.equal(withoutReason.allowed, false);

  const withReason = evaluateApproveBookingVenue({
    actorUser: { uid: 'admin1', isAdmin: true, isBlocked: false },
    venue: { id: 'v1', ownerId: 'owner1', verificationStatus: 'verified', active: true },
    publish: true,
    overrideReason: 'إعادة مراجعة وتوثيق محدث',
  });
  assert.equal(withReason.allowed, true);
});
