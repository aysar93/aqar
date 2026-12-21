'use strict';

const assert = require('node:assert/strict');

const HOST = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
const PROJECT = process.env.GCLOUD_PROJECT || 'demo-aqar';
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

async function req(method, docPath, body, token) {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = `Bearer ${token}`;
  const res = await fetch(`${BASE}/${docPath}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  return { status: res.status, text };
}

async function seed(docPath, fields) {
  const res = await req('PATCH', docPath, { fields }, 'owner');
  if (res.status !== 200) throw new Error(`Seed failed ${docPath}: ${res.status} ${res.text}`);
}

const str = (v) => ({ stringValue: v });
const bool = (v) => ({ booleanValue: v });
const int = (v) => ({ integerValue: String(v) });

async function run() {
  await seed('users/active_u', { isAdmin: bool(false), isBlocked: bool(false) });
  await seed('users/blocked_u', { isAdmin: bool(false), isBlocked: bool(true) });
  await seed('users/admin_u', { isAdmin: bool(true), isBlocked: bool(false) });
  await seed('settings/properties', { lastNumber: int(10) });
  await seed('settings/property_requests', { lastNumber: int(20) });

  const tActive = jwt('active_u');
  const tBlocked = jwt('blocked_u');
  const tAdmin = jwt('admin_u');

  // 1a. Property create with valid R2 mp4/mov/m4v
  for (const [idx, ext] of ['mp4', 'mov', 'm4v'].entries()) {
    const pid = `prop_ok_${idx}`;
    const r = await req('PATCH', `properties/${pid}?currentDocument.exists=false`, {
      fields: {
        userId: str('active_u'),
        publisherUid: str('active_u'),
        status: str('pending'),
        title: str('Villa'),
        views: int(0),
        videoUrl: str(`https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/properties/${pid}/active_u/clip.${ext}`),
        videoThumbnailUrl: str('https://cdn.example.com/thumb.jpg'),
      },
    }, tActive);
    assert.equal(r.status, 200, `Expected 200 for .${ext}, got ${r.status}: ${r.text}`);
  }

  // 1b. Reject .webm, cross-property, cross-owner, external, non-https thumb
  const badVideos = [
    'https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/properties/prop_bad/active_u/clip.webm',
    'https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/properties/other_prop/active_u/clip.mp4',
    'https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/properties/prop_bad/other_u/clip.mp4',
    'https://evil.example.com/clip.mp4',
  ];
  for (const url of badVideos) {
    const r = await req('PATCH', 'properties/prop_bad?currentDocument.exists=false', {
      fields: {
        userId: str('active_u'),
        publisherUid: str('active_u'),
        status: str('pending'),
        title: str('Villa'),
        videoUrl: str(url),
      },
    }, tActive);
    assert.equal(r.status, 403, `Expected 403 for bad videoUrl ${url}, got ${r.status}`);
  }

  const badThumb = await req('PATCH', 'properties/prop_bad_thumb?currentDocument.exists=false', {
    fields: {
      userId: str('active_u'),
      publisherUid: str('active_u'),
      status: str('pending'),
      title: str('Villa'),
      videoThumbnailUrl: str('http://insecure.example.com/thumb.jpg'),
    },
  }, tActive);
  assert.equal(badThumb.status, 403, 'Expected 403 for http:// videoThumbnailUrl');

  // 1c. Legacy videoUrl preserved on update, rejected if changed to external
  await seed('properties/prop_legacy', {
    userId: str('active_u'),
    publisherUid: str('active_u'),
    status: str('pending'),
    title: str('Old'),
    views: int(5),
    videoUrl: str('https://legacy.example.com/old.mp4'),
    videoThumbnailUrl: str('http://legacy.example.com/old.jpg'),
  });
  const keepLegacy = await req('PATCH', 'properties/prop_legacy?currentDocument.exists=true', {
    fields: {
      userId: str('active_u'),
      publisherUid: str('active_u'),
      status: str('pending'),
      title: str('Updated Title'),
      views: int(5),
      videoUrl: str('https://legacy.example.com/old.mp4'),
      videoThumbnailUrl: str('http://legacy.example.com/old.jpg'),
    },
  }, tActive);
  assert.equal(keepLegacy.status, 200, `Expected 200 keeping legacy media, got ${keepLegacy.text}`);

  const changeExternal = await req('PATCH', 'properties/prop_legacy?currentDocument.exists=true', {
    fields: {
      userId: str('active_u'),
      publisherUid: str('active_u'),
      status: str('pending'),
      title: str('Updated Title'),
      views: int(5),
      videoUrl: str('https://evil.example.com/new.mp4'),
      videoThumbnailUrl: str('http://legacy.example.com/old.jpg'),
    },
  }, tActive);
  assert.equal(changeExternal.status, 403, 'Expected 403 changing legacy videoUrl to external');

  // 1d. Admin can create with external videoUrl
  const adminCreate = await req('PATCH', 'properties/prop_admin?currentDocument.exists=false', {
    fields: {
      userId: str('admin_u'),
      publisherUid: str('admin_u'),
      status: str('pending'),
      title: str('Admin Prop'),
      videoUrl: str('https://external.example.com/admin.mp4'),
    },
  }, tAdmin);
  assert.equal(adminCreate.status, 200, `Expected 200 for admin create, got ${adminCreate.text}`);

  // 1e. views +1 & delete require activeUser()
  assert.equal((await req('PATCH', 'properties/prop_legacy?updateMask.fieldPaths=views', { fields: { views: int(6) } }, tBlocked)).status, 403);
  assert.equal((await req('PATCH', 'properties/prop_legacy?updateMask.fieldPaths=views', { fields: { views: int(6) } }, tActive)).status, 200);
  await seed('properties/prop_blocked_del', { userId: str('blocked_u'), publisherUid: str('blocked_u'), status: str('pending') });
  assert.equal((await req('DELETE', 'properties/prop_blocked_del', null, tBlocked)).status, 403);
  assert.equal((await req('DELETE', 'properties/prop_legacy', null, tActive)).status, 200);

  // 2. activeUser() checks on reels, requests, offices, settings counters
  assert.equal((await req('PATCH', 'reel_likes/blocked_u_r1?currentDocument.exists=false', { fields: { userId: str('blocked_u'), reelId: str('r1') } }, tBlocked)).status, 403);
  assert.equal((await req('PATCH', 'reel_likes/active_u_r1?currentDocument.exists=false', { fields: { userId: str('active_u'), reelId: str('r1') } }, tActive)).status, 200);
  await seed('reel_likes/blocked_u_r2', { userId: str('blocked_u'), reelId: str('r2') });
  assert.equal((await req('DELETE', 'reel_likes/blocked_u_r2', null, tBlocked)).status, 403);
  assert.equal((await req('DELETE', 'reel_likes/active_u_r1', null, tActive)).status, 200);

  assert.equal((await req('PATCH', 'reel_saves/blocked_u_r1?currentDocument.exists=false', { fields: { userId: str('blocked_u'), reelId: str('r1') } }, tBlocked)).status, 403);
  assert.equal((await req('PATCH', 'reel_saves/active_u_r1?currentDocument.exists=false', { fields: { userId: str('active_u'), reelId: str('r1') } }, tActive)).status, 200);
  await seed('reel_saves/blocked_u_r2', { userId: str('blocked_u'), reelId: str('r2') });
  assert.equal((await req('DELETE', 'reel_saves/blocked_u_r2', null, tBlocked)).status, 403);
  assert.equal((await req('DELETE', 'reel_saves/active_u_r1', null, tActive)).status, 200);

  assert.equal((await req('PATCH', 'reel_reports/blocked_u_r1?currentDocument.exists=false', { fields: { userId: str('blocked_u'), reelId: str('r1'), status: str('open') } }, tBlocked)).status, 403);
  assert.equal((await req('PATCH', 'reel_reports/active_u_r1?currentDocument.exists=false', { fields: { userId: str('active_u'), reelId: str('r1'), status: str('open') } }, tActive)).status, 200);

  await seed('property_requests/pr_b', { userId: str('blocked_u'), status: str('pending') });
  assert.equal((await req('DELETE', 'property_requests/pr_b', null, tBlocked)).status, 403);
  await seed('officeRequests/or_b', { ownerId: str('blocked_u'), status: str('pending') });
  assert.equal((await req('DELETE', 'officeRequests/or_b', null, tBlocked)).status, 403);
  await seed('offices/of_b', { ownerId: str('blocked_u'), status: str('active') });
  assert.equal((await req('DELETE', 'offices/of_b', null, tBlocked)).status, 403);

  assert.equal((await req('PATCH', 'settings/properties?updateMask.fieldPaths=lastNumber', { fields: { lastNumber: int(11) } }, tBlocked)).status, 403);
  assert.equal((await req('PATCH', 'settings/properties?updateMask.fieldPaths=lastNumber', { fields: { lastNumber: int(11) } }, tActive)).status, 200);
  assert.equal((await req('PATCH', 'settings/property_requests?updateMask.fieldPaths=lastNumber', { fields: { lastNumber: int(21) } }, tBlocked)).status, 403);
  assert.equal((await req('PATCH', 'settings/property_requests?updateMask.fieldPaths=lastNumber', { fields: { lastNumber: int(21) } }, tActive)).status, 200);

  // 3. Server-only deny rules
  await seed('pending_video_uploads/u1', { a: str('b') });
  await seed('property_video_upload_limits/l1', { a: str('b') });
  assert.equal((await req('GET', 'pending_video_uploads/u1', null, tAdmin)).status, 403);
  assert.equal((await req('PATCH', 'pending_video_uploads/u2', { fields: { a: str('b') } }, tAdmin)).status, 403);
  assert.equal((await req('GET', 'property_video_upload_limits/l1', null, tAdmin)).status, 403);
  assert.equal((await req('PATCH', 'property_video_upload_limits/l2', { fields: { a: str('b') } }, tAdmin)).status, 403);

  // 4. /users/{userId} protected fields
  for (const field of ['isAdmin', 'isBlocked', 'canManageRepresentativeFinance', 'canReviewBookingPayments', 'isRepresentative', 'representativeStatus']) {
    const val = field === 'representativeStatus' ? str('active') : bool(true);
    const r = await req('PATCH', `users/active_u?updateMask.fieldPaths=${field}`, { fields: { [field]: val } }, tActive);
    assert.equal(r.status, 403, `Expected 403 for user modifying ${field}`);
  }

  console.log('ALL G20 RULES VERIFICATION CHECKS PASSED');
}

run().catch((e) => { console.error(e); process.exit(1); });
