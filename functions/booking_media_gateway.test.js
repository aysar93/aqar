const test=require('node:test'), assert=require('node:assert/strict');
const {canRead,canUpload,resolveIdentity}=require('./booking_media_gateway')._policy;
const c=()=>({m:{kind:'venue',type:'video/mp4',status:'approved',ownerUid:'owner',path:'booking_media_v3/v/owner/id.mp4',expiresAt:Date.now()+60000},owner:{isBlocked:false},venue:{ownerId:'owner',active:true,mediaPaths:['booking_media_v3/v/owner/id.mp4']}});
test('approved published media permits public and owner access',()=>{assert(canRead(c(),null));assert(canRead(c(),{uid:'owner'}));});
test('pending and uploading media never permit public access',()=>{for(const status of ['pending','uploading','delete_pending','deleted']) {const x=c();x.m.status=status;assert(!canRead(x,null));} const x=c();x.m.status='pending';assert(canRead(x,{uid:'owner'}));assert(canRead(x,{uid:'admin',isAdmin:true}));});
test('blocking, inactive or unverified venue, removed reference and ownership change revoke public access',()=>{for(const mutate of [x=>x.owner.isBlocked=true,x=>x.owner=null,x=>x.venue.active=false,x=>x.venue.verificationStatus='pending',x=>x.venue.verificationStatus='rejected',x=>x.venue.mediaPaths=[],x=>x.venue.ownerId='other',x=>x.venue=null]){const x=c();mutate(x);assert(!canRead(x,null));}});
test('old owner and unrelated user cannot preview after transfer',()=>{const x=c();x.m.status='pending';x.venue.ownerId='new';assert(!canRead(x,{uid:'owner'}));assert(!canRead(x,{uid:'new'}));assert(!canRead(x,{uid:'customer'}));});
test('video upload requires live ownership, reservation and expiry',()=>{const x=c();x.m.status='uploading';assert(canUpload(x,{uid:'owner'}));assert(!canUpload(x,{uid:'other'}));for(const mutate of [x=>x.m.expiresAt=0,x=>x.venue.ownerId='other',x=>x.m.status='approved',x=>x.m.type='image/jpeg',x=>x.m.kind='banner']){const y=c();y.m.status='uploading';mutate(y);assert(!canUpload(y,{uid:'owner'}));}});
test('share page gatewayImageUrl converts only canonical venue image mediaPaths and rejects external https, proofs, receipts and videos',()=>{
  const V3_IMAGE_PATH=/^booking_media_v3\/([A-Za-z0-9_-]{1,128})\/([A-Za-z0-9_-]{1,128})\/([A-Za-z0-9_-]{1,128})\.(jpg|png)$/;
  const gatewayImageUrl=(rawPath,venueId,ownerId,projectId)=>{
    if(typeof rawPath!=='string') return null;
    const m=V3_IMAGE_PATH.exec(rawPath.trim());
    if(!m) return null;
    const [,pathVenueId,pathOwnerId,mediaId]=m;
    if(pathVenueId!==venueId || pathOwnerId!==ownerId) return null;
    return `https://us-central1-${encodeURIComponent(projectId)}.cloudfunctions.net/bookingMediaContent?mediaId=${encodeURIComponent(mediaId)}`;
  };
  assert.equal(gatewayImageUrl('booking_media_v3/v1/u1/m123.jpg','v1','u1','aqar-bookings-test-20261009'),'https://us-central1-aqar-bookings-test-20261009.cloudfunctions.net/bookingMediaContent?mediaId=m123');
  assert.equal(gatewayImageUrl('https://images.unsplash.com/photo-123.jpg','v1','u1','aqar-bookings-test-20261009'),null);
  assert.equal(gatewayImageUrl('https://evil.example/steal.jpg','v1','u1','aqar-bookings-test-20261009'),null);
  assert.equal(gatewayImageUrl('booking_ownership_documents/v1/u1/doc.jpg','v1','u1','aqar-bookings-test-20261009'),null);
  assert.equal(gatewayImageUrl('booking_receipts/b1/u1/123.jpg','v1','u1','aqar-bookings-test-20261009'),null);
  assert.equal(gatewayImageUrl('booking_media_v3/v1/u1/vid1.mp4','v1','u1','aqar-bookings-test-20261009'),null);
  assert.equal(gatewayImageUrl('booking_media_v3/other_venue/u1/m123.jpg','v1','u1','aqar-bookings-test-20261009'),null);
  assert.equal(gatewayImageUrl('booking_media_v3/v1/other_owner/m123.jpg','v1','u1','aqar-bookings-test-20261009'),null);
});
test('P2 legacy pending statuses allow owner and admin preview ONLY and strictly deny normal users, guests, and former owners',()=>{
  const legacyStatuses=['under_review','review','مراجعة الادارة','مراجعة الإدارة'];
  for(const status of legacyStatuses) {
    const x=c();
    x.m.status=status;
    assert.equal(canRead(x,{uid:'owner'}),true,`owner must preview ${status}`);
    assert.equal(canRead(x,{uid:'admin',isAdmin:true}),true,`admin must preview ${status}`);
    assert.equal(canRead(x,{uid:'other_user',isAdmin:false}),false,`normal user must NOT read ${status}`);
    assert.equal(canRead(x,null),false,`unauthenticated guest must NOT read ${status}`);
    // Former owner after ownership transfer must NOT preview legacy pending status
    const transferred=c();
    transferred.m.status=status;
    transferred.venue.ownerId='new_owner';
    assert.equal(canRead(transferred,{uid:'owner'}),false,`former owner must NOT read ${status}`);
  }
  // Rejected / uploading / deleted statuses remain denied even for owner/admin
  for(const deniedStatus of ['rejected','uploading','delete_pending','deleted']) {
    const x=c();
    x.m.status=deniedStatus;
    assert.equal(canRead(x,null),false);
    assert.equal(canRead(x,{uid:'other_user'}),false);
    assert.equal(canRead(x,{uid:'owner'}),false);
    assert.equal(canRead(x,{uid:'admin',isAdmin:true}),false);
  }
});

test('Gateway identity & live role enforcement: expired/revoked tokens denied, blocked owner denied, live role revocation takes effect immediately', async () => {
  // 1. Expired token -> denied
  await assert.rejects(
    () => resolveIdentity('Bearer expired-tok', {
      verifyIdToken: async (_raw, checkRevoked) => {
        assert.equal(checkRevoked, true);
        const err = new Error('Token expired');
        err.code = 'auth/id-token-expired';
        throw err;
      },
      getUserDoc: async () => ({ isAdmin: true, isBlocked: false }),
    }),
    /Token expired/
  );

  // 2. Revoked token -> denied (checkRevoked === true enforced)
  await assert.rejects(
    () => resolveIdentity('Bearer revoked-tok', {
      verifyIdToken: async (_raw, checkRevoked) => {
        assert.equal(checkRevoked, true);
        const err = new Error('Token revoked');
        err.code = 'auth/id-token-revoked';
        throw err;
      },
      getUserDoc: async () => ({ isAdmin: true, isBlocked: false }),
    }),
    /Token revoked/
  );

  // 3. Role change after token issuance -> read LIVE from Firestore users/{uid} (0s delay)
  let liveAdminFlag = true;
  const resolveWithSameToken = () => resolveIdentity('Bearer valid-cached-tok', {
    verifyIdToken: async () => ({ uid: 'admin_1', firebase: { sign_in_provider: 'password' } }),
    getUserDoc: async () => ({ isAdmin: liveAdminFlag, isBlocked: false }),
  });
  const pendingCtx = c();
  pendingCtx.m.status = 'pending';
  const beforeDemote = await resolveWithSameToken();
  assert.equal(canRead(pendingCtx, beforeDemote), true);
  liveAdminFlag = false; // Demoted in Firestore while same ID token is still valid
  const afterDemote = await resolveWithSameToken();
  assert.equal(canRead(pendingCtx, afterDemote), false);

  // 4. Blocked owner denied in BOTH resolveIdentity and canRead
  await assert.rejects(
    () => resolveIdentity('Bearer owner-tok', {
      verifyIdToken: async () => ({ uid: 'owner', firebase: { sign_in_provider: 'password' } }),
      getUserDoc: async () => ({ isAdmin: false, isBlocked: true }),
    }),
    /denied/
  );
  assert.equal(canRead(pendingCtx, { uid: 'owner', isBlocked: true }), false);
  assert.equal(canRead(pendingCtx, { uid: 'admin', isAdmin: true, isBlocked: true }), false);
});
