// Booking-only lifecycle. Provider identifiers and secrets never come from clients.
const {onCall, HttpsError} = require('firebase-functions/v2/https');
const {onSchedule} = require('firebase-functions/v2/scheduler');

const {getFirestore, FieldValue} = require('firebase-admin/firestore');
const {
  isBookingVideoPath,
  isPubliclyEligibleBookingVenue,
  isAutoManagedBookingReel,
  buildBookingVenueReelId,
  writeBookingVenueReelsInTx,
} = require('./booking_venue_reels_sync');
const {bookingStorageBucket} = require('./booking_storage_bucket');
const {randomUUID} = require('node:crypto');
const sharp = require('sharp');
const {LIMITS, validId, imageBytes} = require('./booking_media_policy');
const db = getFirestore();
function safeId(id) {
  try { return validId(id); }
  catch (_) { throw new HttpsError('invalid-argument', 'معرّف غير صالح'); }
}
const ref = id => db.doc(`booking_media_reviews/${safeId(id)}`);
const error = message => { throw new HttpsError('failed-precondition', message); };
async function actor(r, tx) {
  if (!r.auth || r.auth.token?.firebase?.sign_in_provider === 'anonymous') throw new HttpsError('unauthenticated','سجل الدخول');
  const u = (await tx.get(db.doc(`users/${r.auth.uid}`))).data();
  if (!u || u.isBlocked) throw new HttpsError('permission-denied','الحساب غير متاح');
  return {...u, uid:r.auth.uid};
}
async function reserve(r, type, size) {
  const data = r.data || {};
  const kind = data.kind === 'banner' ? 'banner' : 'venue';
  const venueId = kind === 'venue' || data.venueId ? safeId(data.venueId) : 'banners';
  const mediaId = randomUUID();
  const extension = type === 'video/mp4' ? 'mp4' : type === 'image/png' ? 'png' : 'jpg';
  await db.runTransaction(async tx=>{
    const u = await actor(r,tx);
    const v = kind === 'venue' ? (await tx.get(db.doc(`booking_venues/${venueId}`))).data() : null;
    if (kind === 'banner' ? u.isAdmin !== true : !v || v.ownerId !== u.uid) error('صلاحية المالك أو الإدارة مطلوبة');
    const ownerUid = kind === 'venue' ? v.ownerId : u.uid;
    const records = await tx.get(db.collection('booking_media_reviews').where('venueId','==',venueId));
    const rateRef = db.doc(`booking_media_limits/${u.uid}_${new Date().toISOString().slice(0,10)}`);
    const rate = (await tx.get(rateRef)).data() || {};
    if (records.docs.filter(d=>!['deleted','removed'].includes(d.data().status)).length >= (kind==='banner'?200:LIMITS.files) || (rate.files||0)>=LIMITS.dailyFiles || (rate.bytes||0)+size>LIMITS.dailyBytes) error('تجاوز حصة الوسائط');
    tx.set(rateRef,{files:(rate.files||0)+1,bytes:(rate.bytes||0)+size});
    const path = `booking_media_v3/${venueId}/${ownerUid}/${mediaId}.${extension}`;
    tx.create(ref(mediaId),{schemaVersion:3,kind,venueId,ownerUid,ownerId:ownerUid,provider:'firebase',path,type,status:'uploading',size,createdAt:FieldValue.serverTimestamp(),expiresAt:Date.now()+24*3600000,attempts:0});
  });
  return {mediaId,path:(await ref(mediaId).get()).data().path};
}
exports.uploadBookingImage = onCall({timeoutSeconds:300,memory:'512MiB'},async r=>{
  await actor(r,{get:reference=>reference.get()});
  let file;
  try {
    const source=imageBytes(r.data.base64);
    // Decode and re-encode, matching the validation Cloudinary previously supplied.
    // Pixel bound also prevents compressed decompression bombs; strip metadata.
    const bytes=await sharp(source.bytes,{limitInputPixels:40000000,failOn:'error'})
      .rotate().resize({width:2560,height:2560,fit:'inside',withoutEnlargement:true})
      .jpeg({quality:80}).toBuffer();
    if(!bytes.length || bytes.length>LIMITS.image) throw Error('image_limit');
    file={bytes,type:'image/jpeg'};
  } catch (_) { error('صورة أو حجم غير صالح'); }
  const result = await reserve(r,file.type,file.bytes.length);
  // No download tokens or public ACLs. Client uploads to this image namespace are denied.
  await bookingStorageBucket().file(result.path).save(file.bytes,{resumable:false,preconditionOpts:{ifGenerationMatch:0},metadata:{contentType:file.type,cacheControl:'private, no-store'}});
  await finish(r,result.mediaId);
  return result;
});
exports.reserveBookingVideo = onCall(async r=>{
  await actor(r,{get:reference=>reference.get()});
  const data = r.data || {};
  if(data.kind==='banner' || !Number.isSafeInteger(data.size) || data.size<12 || data.size>LIMITS.video) error('حجم فيديو غير صالح');
  return reserve(r,'video/mp4',data.size);
});
async function finish(r,mediaId) {
  const mRef=ref(mediaId), m=(await mRef.get()).data();
  if(!m || m.provider!=='firebase' || m.status!=='uploading' || m.expiresAt<Date.now() || m.ownerUid!==r.auth?.uid || !canonical(m,mediaId)) error('ملف غير صالح');
  const bucket=bookingStorageBucket(), file=bucket.file(m.path);
  if(m.type==='video/mp4' && !(await file.exists())[0]) {
    // Recheck before assembly; chunks never grant access to the final namespace.
    const u=await actor(r,{get:reference=>reference.get()});
    const v=(await db.doc('booking_venues/'+m.venueId).get()).data();
    if(v?.ownerId!==u.uid) error('تغيرت الصلاحيات');
    const count=Math.ceil(m.size/(4*1024*1024));
    const parts=Array.from({length:count},(_,i)=>bucket.file('_booking_upload_parts/'+mediaId+'/'+i));
    for(let i=0;i<count;i++) {
      let meta;
      try { [meta]=await parts[i].getMetadata(); }
      catch(e) { if(e.code===404) error('رفع غير مكتمل؛ أعد محاولة رفع الأجزاء'); throw e; }
      if(Number(meta.size)!==Math.min(4*1024*1024,m.size-i*4*1024*1024)) error('رفع غير مكتمل');
    }
    await bucket.combine(parts,file,{ifGenerationMatch:0});
  }
  // Also repair metadata when compose succeeded but a previous request ended early.
  if(m.type==='video/mp4') await file.setMetadata({contentType:m.type,cacheControl:'private, no-store'});
  const [meta]=await file.getMetadata();
  if(Number(meta.size)!==m.size || meta.contentType!==m.type) error('حجم أو نوع غير صالح');
  const [head]=await file.download({start:0,end:11});
  if(m.type==='video/mp4' && (head.length<12 || head.toString('ascii',4,8)!=='ftyp')) error('فيديو MP4 غير صالح');
  // Remove any Firebase download token introduced by a client SDK upload.
  await file.setMetadata({cacheControl:'private, no-store',metadata:{firebaseStorageDownloadTokens:null}});
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), current=(await tx.get(mRef)).data();
    const v=m.kind==='venue'?(await tx.get(db.doc(`booking_venues/${m.venueId}`))).data():null;
    if(current.status!=='uploading' || current.expiresAt<Date.now() || (m.kind==='venue'?v?.ownerId!==u.uid:u.isAdmin!==true)) error('تغيرت الصلاحيات');
    tx.update(mRef,{status:'pending',generation:String(meta.generation)});
  });
}
exports.finishBookingVideo = onCall(async r=>{
  const u=await actor(r,{get:reference=>reference.get()});
  const id=safeId(r.data?.mediaId), m=(await ref(id).get()).data();
  const v=m?.kind==='venue'?(await db.doc('booking_venues/'+m.venueId).get()).data():null;
  if(m && m.type==='video/mp4' && m.ownerUid===u.uid && v?.ownerId===u.uid && ['pending','approved'].includes(m.status)) {
    await bookingStorageBucket().deleteFiles({prefix:'_booking_upload_parts/'+id+'/'});
    return {ok:true};
  }
  await finish(r,id);
  await bookingStorageBucket().deleteFiles({prefix:'_booking_upload_parts/'+id+'/'});
  return {ok:true};
});
function canonical(m,id) {
  const extension={'image/jpeg':'jpg','image/png':'png','video/mp4':'mp4'}[m.type];
  return extension && m.path===`booking_media_v3/${validId(m.venueId)}/${validId(m.ownerUid)}/${validId(id)}.${extension}`;
}
exports.reviewBookingExternalMedia = onCall(async r=>{
  const preActor = await actor(r,{get:reference=>reference.get()});
  if (preActor.isAdmin !== true) {
    throw new HttpsError('permission-denied', 'صلاحية الإدارة مطلوبة لتنفيذ هذا القرار');
  }
  const mRef=ref(r.data?.mediaId);
  if(typeof r.data?.approved!=='boolean') error('قرار غير صالح');
  const rawReason = typeof r.data?.reason === 'string' ? r.data.reason.trim().slice(0, 1000) : '';
  const pendingStatuses = ['pending', 'under_review', 'review', 'مراجعة الادارة', 'مراجعة الإدارة'];
  const isPendingStatus = (status) => {
    const normalized = typeof status === 'string' ? status.trim() : '';
    return pendingStatuses.includes(normalized) || pendingStatuses.includes(normalized.toLowerCase());
  };
  const resolveOwnerUid = (doc) => {
    if (typeof doc?.ownerUid === 'string' && doc.ownerUid.trim()) return doc.ownerUid.trim();
    if (typeof doc?.ownerId === 'string' && doc.ownerId.trim()) return doc.ownerId.trim();
    return '';
  };
  let verifiedPath = null;
  if (r.data.approved) {
    const pre = (await mRef.get()).data();
    if (!pre) error('طلب مراجعة الوسائط غير موجود');
    if (![2, 3].includes(pre.schemaVersion)) error('مخطط طلب الوسائط غير مدعوم');
    if (!isPendingStatus(pre.status)) error('طلب الوسائط لم يعد بانتظار المراجعة');
    if (!pre.path || (pre.schemaVersion === 3 && !canonical(pre, mRef.id))) error('مسار الملف غير صالح');
    if (pre.provider === 'firebase') {
      const [fileExists] = await bookingStorageBucket().file(pre.path).exists();
      if (!fileExists) error('ملف الوسائط غير موجود في التخزين');
    }
    verifiedPath = pre.path;
  }
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), m=(await tx.get(mRef)).data();
    if (u.isAdmin !== true) error('صلاحية الإدارة مطلوبة لتنفيذ هذا القرار');
    if (!m) error('طلب مراجعة الوسائط غير موجود');
    if (![2, 3].includes(m.schemaVersion)) error('مخطط طلب الوسائط غير مدعوم');
    if (!isPendingStatus(m.status)) error('طلب الوسائط لم يعد بانتظار المراجعة');
    const mediaOwnerUid = resolveOwnerUid(m);
    if (!mediaOwnerUid) error('بيانات مالك الوسائط غير مكتملة');
    if (u.uid === mediaOwnerUid) error('مراجعة إدارية مستقلة مطلوبة: لا يمكن للمسؤول اعتماد وسائط مكان يملكه بنفسه');
    if(r.data.approved && m.path !== verifiedPath) error('مسار الملف تغير أثناء المراجعة');
    const vRef=db.doc(`booking_venues/${m.venueId}`), v=m.kind==='venue'?(await tx.get(vRef)).data():null;
    const owner=(await tx.get(db.doc(`users/${mediaOwnerUid}`))).data();
    if(r.data.approved && (!owner || owner.isBlocked)) error('المالك غير متاح');
    if(m.kind==='venue' && (!v || v.ownerId!==mediaOwnerUid || (v.mediaPaths||[]).length>=20 && r.data.approved)) error('تغير المالك أو تجاوز حد الملفات');
    const shouldAutoCreateReel =
      m.kind === 'venue' &&
      r.data.approved &&
      isBookingVideoPath(m.path) &&
      isPubliclyEligibleBookingVenue(v);
    const existingReelSnaps = new Map();
    if (shouldAutoCreateReel) {
      const reelId = buildBookingVenueReelId(m.venueId, m.path);
      existingReelSnaps.set(reelId, await tx.get(db.doc(`booking_reels/${reelId}`)));
    }
    tx.update(mRef,{
      status:r.data.approved?'approved':'delete_pending',
      reviewDecision:r.data.approved?'approved':'rejected',
      rejectionReason:r.data.approved?FieldValue.delete():(rawReason || 'لم تستوفِ الوسائط شروط النشر'),
      reviewedBy:u.uid,
      reviewedAt:FieldValue.serverTimestamp(),
    });
    if(m.kind==='venue' && r.data.approved) tx.update(vRef,{mediaPaths:FieldValue.arrayUnion(m.path)});
    if (shouldAutoCreateReel) {
      const nextMediaPaths = Array.isArray(v.mediaPaths)
        ? [...v.mediaPaths, m.path]
        : [m.path];
      writeBookingVenueReelsInTx({
        tx,
        db,
        venueId: m.venueId,
        venueData: v,
        videoPaths: [m.path],
        allMediaPaths: nextMediaPaths,
        existingSnapsByReelId: existingReelSnaps,
        mediaIdByPath: { [m.path]: mRef.id },
        FieldValueImpl: FieldValue,
      });
    }
    tx.create(db.collection('booking_venue_audit').doc(),{venueId:m.venueId,actorUid:u.uid,action:'reviewExternalMedia',mediaId:mRef.id,approved:r.data.approved,reason:rawReason || null,createdAt:FieldValue.serverTimestamp()});
    if(mediaOwnerUid) {
      const venueTitle = v?.name ? ` (${v.name})` : '';
      tx.create(db.collection('notifications').doc(),{
        userId:mediaOwnerUid,
        type:'booking_media_review',
        target:'user',
        deliveryType:'external',
        venueId:m.venueId,
        mediaId:mRef.id,
        title:r.data.approved?'تمت الموافقة على وسائط مكانك':'تم رفض وسائط مكانك',
        message:r.data.approved
          ? `تمت الموافقة على الوسائط الجديدة لمكانك${venueTitle} وأصبحت منشورة.`
          : `تم رفض الوسائط الجديدة لمكانك${venueTitle}${rawReason ? `: ${rawReason}` : '.'}`,
        isRead:false,
        readBy:[],
        createdAt:FieldValue.serverTimestamp(),
      });
    }
  }); return {ok:true};
});
exports.removeBookingExternalMedia = onCall(async r=>{
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx);
    const path = typeof r.data?.path === 'string' ? r.data.path : '';
    if (!path || path.length > 512) error('ملف غير صالح');
    const records=await tx.get(db.collection('booking_media_reviews').where('path','==',path));
    if(records.size!==1) error('ملف غير صالح');
    const doc=records.docs[0], m=doc.data();
    const vRef=db.doc(`booking_venues/${safeId(m.venueId)}`), v=(await tx.get(vRef)).data();
    if(![2,3].includes(m.schemaVersion) || m.kind!=='venue' || m.venueId!==r.data.venueId || !v || v.ownerId!==u.uid && u.isAdmin!==true) error('للمالك أو الإدارة فقط');
    // Repeated removals must preserve the abandoned-upload delay and retries.
    if(['deleted','delete_pending'].includes(m.status)) return;
    const reelRef = isBookingVideoPath(m.path)
      ? db.doc(`booking_reels/${buildBookingVenueReelId(m.venueId, m.path)}`)
      : null;
    const reelSnap = reelRef ? await tx.get(reelRef) : null;
    tx.update(vRef,{mediaPaths:FieldValue.arrayRemove(m.path)});
    tx.update(doc.ref,{status:'delete_pending',nextAttemptAt:m.status==='uploading'?m.expiresAt:0,removedBy:u.uid,removedAt:FieldValue.serverTimestamp()});
    if (reelSnap && reelSnap.exists && isAutoManagedBookingReel(reelSnap.data())) {
      tx.set(reelRef, {
        active: false,
        deactivatedReason: 'media_removed',
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }
    tx.create(db.collection('booking_venue_audit').doc(),{venueId:m.venueId,actorUid:u.uid,action:'removeExternalMedia',mediaId:doc.id,createdAt:FieldValue.serverTimestamp()});
  }); return {ok:true,deletionQueued:true};
});
async function referenced(m) {
  const [venues,banners,reels,bookingReels,other,home,properties,propertyImages]=await Promise.all([
    db.collection('booking_venues').where('mediaPaths','array-contains',m.path).get(),
    db.collection('booking_banners').where('imageUrl','==',m.path).get(),
    db.collection('reels').get(),
    db.collection('booking_reels').where('mediaPath','==',m.path).get(),
    db.collection('booking_media_reviews').where('path','==',m.path).get(),
    db.collection('banners').where('imageUrl','==',m.path).get(),
    db.collection('properties').where('imageUrl','==',m.path).get(),
    db.collection('properties').where('images','array-contains',m.path).get()
  ]);
  const activeBookingReelRef = bookingReels.docs.some(d=>d.data()?.active === true);
  return !venues.empty || !banners.empty || !home.empty || !properties.empty || !propertyImages.empty || activeBookingReelRef || reels.docs.some(d=>JSON.stringify(d.data()).includes(m.path) || m.key && JSON.stringify(d.data()).includes(m.key)) || other.docs.some(d=>!['delete_pending','deleted','removed'].includes(d.data().status));
}
async function clean(doc) {
  const m=doc.data();
  if(await referenced(m)) return;
  if(m.provider!=='firebase' || m.schemaVersion!==3 || !canonical(m,doc.id)) error('legacy_asset_retained');
  const file=bookingStorageBucket().file(m.path);
  // Generation protects against deleting a replaced object, including abandoned uploads.
  const [exists]=await file.exists();
  if(exists) {const [meta]=await file.getMetadata(); await file.delete({ifGenerationMatch:m.generation || meta.generation,ignoreNotFound:true});}
  await bookingStorageBucket().deleteFiles({prefix:'_booking_upload_parts/'+doc.id+'/'});
  await doc.ref.update({status:'deleted',deletedAt:FieldValue.serverTimestamp(),lastError:FieldValue.delete()});
}
exports.cleanupBookingExternalMedia = onSchedule({schedule:'every 60 minutes',timeoutSeconds:540},async()=>{
  // External v2 assets are retained. Firebase v3 reservations cover every upload, including orphans.
  await cleanupLegacy();
  const docs=await db.collection('booking_media_reviews').where('schemaVersion','==',3).get();
  let processed=0; const deadline=Date.now()+420000;
  for(const doc of docs.docs) {
    let m=doc.data();
    if(['uploading','pending'].includes(m.status) && m.expiresAt<Date.now()) {
      await db.runTransaction(async tx=>{const fresh=(await tx.get(doc.ref)).data(); if(fresh.status===m.status && fresh.expiresAt<Date.now()) tx.update(doc.ref,{status:'delete_pending'});});
      m=(await doc.ref.get()).data();
    }
    if(m.status!=='delete_pending' || (m.nextAttemptAt||0)>Date.now()) continue;
    if(++processed>50 || Date.now()>deadline) break;
    try {await clean(await doc.ref.get());}
    catch (_) { const attempts=(m.attempts||0)+1; await doc.ref.update({attempts,lastError:'provider_delete_failed',nextAttemptAt:Date.now()+Math.min(24*3600000,60000*2**Math.min(attempts,10))}); }
  }
});
exports.saveBookingBanner = onCall(async r=>{
  await actor(r,{get:reference=>reference.get()});
  const data = r.data || {};
  const bannerId=data.bannerId?safeId(data.bannerId):randomUUID(), bRef=db.doc(`booking_banners/${bannerId}`), d=data.banner;
  if(!d || !['chalet','hall','farm','external'].includes(d.type) || typeof d.targetId!=='string' || typeof d.title!=='string' || d.title.length>200 || typeof d.subtitle!=='string' || d.subtitle.length>1000 || typeof d.isActive!=='boolean' || !Number.isSafeInteger(d.order)) error('بنر غير صالح');
  const rawCta = typeof d.ctaText === 'string' ? d.ctaText.trim() : '';
  if (rawCta.length > 40) error('نص الزر طويل جداً (الحد الأقصى 40 حرفاً)');
  const ctaText = rawCta.length > 0 ? rawCta : null;
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx); if(u.isAdmin!==true) error('للإدارة فقط');
    const old=(await tx.get(bRef)).data();
    const mediaId=data.mediaId || old?.mediaId;
    const mRef=mediaId?ref(mediaId):null, m=mRef?(await tx.get(mRef)).data():null;
    const oldRef=old?.mediaId && old.mediaId!==mediaId?ref(old.mediaId):null;
    if(oldRef) await tx.get(oldRef);
    if(d.type==='external') {let target; try {target=new URL(d.targetId);} catch (_) {error('رابط غير صالح');} if(target.protocol!=='https:') error('رابط غير صالح');}
    else {const v=(await tx.get(db.doc(`booking_venues/${safeId(d.targetId)}`))).data(); if(!v || v.category!==d.type) error('مكان غير صالح');}
    if(m && m.venueId!== (d.type==='external'?'banners':d.targetId)) error('الصورة مخصصة لوجهة أخرى');
    if(m && m.bannerId && m.bannerId!==bannerId) error('الملف مرتبط ببنر آخر');
    if(m && (m.kind!=='banner' || !['pending','approved'].includes(m.status) || m.expiresAt<Date.now() && m.status==='pending')) error('وسيط بنر غير صالح');
    if(mediaId && !m) error('ملف غير موجود');
    if(!m && !old) error('صورة البنر مطلوبة');
    tx.set(bRef,{title:d.title,subtitle:d.subtitle,ctaText,type:d.type,targetId:d.targetId,isActive:d.isActive,order:d.order,imageUrl:m?m.path:old.imageUrl,...(mediaId?{mediaId}:{}),createdAt:old?.createdAt||FieldValue.serverTimestamp(),updatedAt:FieldValue.serverTimestamp()});
    if(m) tx.update(mRef,{status:'approved',reviewedBy:u.uid,reviewedAt:FieldValue.serverTimestamp(),bannerId});
    if(oldRef) tx.update(oldRef,{status:'delete_pending'});
    if(old && !old.mediaId && m) tx.create(db.collection('booking_legacy_media_retained').doc(),{bannerId,imageUrl:old.imageUrl,reason:'replaced_legacy_banner',retainedAt:FieldValue.serverTimestamp()});
    tx.create(db.collection('booking_venue_audit').doc(),{venueId:'banners',actorUid:u.uid,action:'saveBanner',bannerId,createdAt:FieldValue.serverTimestamp()});
  }); return {id:bannerId};
});
exports.deleteBookingBanner = onCall(async r=>{
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx); if(u.isAdmin!==true) error('للإدارة فقط');
    const bRef=db.doc(`booking_banners/${safeId(r.data?.bannerId)}`), b=(await tx.get(bRef)).data();
    const mRef=b?.mediaId?ref(b.mediaId):null; if(mRef) await tx.get(mRef);
    if(mRef) tx.update(mRef,{status:'delete_pending'});
    if(b && !b.mediaId) tx.create(db.collection('booking_legacy_media_retained').doc(),{bannerId:bRef.id,imageUrl:b.imageUrl,reason:'deleted_legacy_banner',retainedAt:FieldValue.serverTimestamp()});
    tx.delete(bRef);
    tx.create(db.collection('booking_venue_audit').doc(),{venueId:'banners',actorUid:u.uid,action:'deleteBanner',bannerId:bRef.id,legacyFileRetained:!mRef,createdAt:FieldValue.serverTimestamp()});
  }); return {ok:true,deletionQueued:true};
});

async function cleanupLegacy() {
  const jobs=await db.collection('booking_legacy_media_deletions').where('status','==','pending').limit(50).get();
  for(const job of jobs.docs) {
    const d=job.data(); if((d.nextAttemptAt||0)>Date.now()) continue;
    try {
      if(!/^booking_media\/[^/]+\/[^/]+\/[A-Za-z0-9_-]+\.(jpg|png|mp4)$/.test(d.path)) error('invalid_legacy_path');
      const m=(await db.doc(`booking_media_reviews/${d.mediaId}`).get()).data();
      if(!m || m.status!=='removed' || m.path!==d.path || await referenced({...m,path:d.path})) continue;
      await bookingStorageBucket().file(d.path).delete({ignoreNotFound:true});
      await job.ref.update({status:'done',completedAt:FieldValue.serverTimestamp()});
    } catch (_) {
      const attempts=(d.attempts||0)+1;
      await job.ref.update({attempts,lastError:'legacy_delete_failed',nextAttemptAt:Date.now()+Math.min(86400000,60000*2**Math.min(attempts,10))});
    }
  }
}
