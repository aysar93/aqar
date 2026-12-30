const {onCall, HttpsError} = require('firebase-functions/v2/https');
const {onDocumentWritten} = require('firebase-functions/v2/firestore');
const {onSchedule} = require('firebase-functions/v2/scheduler');
const {getFirestore, FieldValue} = require('firebase-admin/firestore');
const {bookingStorageBucket} = require('./booking_storage_bucket');
const {createHash, randomBytes} = require('node:crypto');
const {overlaps, blocks, money, venueDeposit, pricingConfig, quote, cancellationPolicy, refund, ownerSettlement, refundSettlement, resolveBookingRecipients, validateGuestInput} = require('./booking_policy');
const db = getFirestore();
const discovery = require('./booking_discovery');
const {CONFIG, available, recipient} = require('./payment_accounts');
async function validReceiptFile(file, meta) {
  if(meta.contentType!=='image/jpeg' || !Number.isSafeInteger(Number(meta.size)) || Number(meta.size)<=0 || Number(meta.size)>10*1024*1024) return false;
  const [bytes]=await file.download();
  if(bytes.length!==Number(meta.size) || bytes[0]!==255 || bytes[1]!==216 || bytes.at(-2)!==255 || bytes.at(-1)!==217) return false;
  try {
    await require('sharp')(bytes,{limitInputPixels:40000000,failOn:'warning'}).jpeg().toBuffer();
    return true;
  } catch (_) { return false; }
}
exports.discardInvalidBookingReceipt = onCall({memory:'512MiB',timeoutSeconds:120},async r=>{
  const u=await actor(r),bookingId=id(r.data.bookingId),path=text(r.data.path,512);
  if(!path.startsWith(`booking_receipts/${bookingId}/${u.uid}/`) || !/\/[0-9]+\.jpg$/.test(path)) fail('إيصال غير صالح');
  const b=(await db.doc(`bookings/${bookingId}`).get()).data();
  if(!b || b.customerId!==u.uid || b.receiptPath===path) fail('لا يمكن إزالة إيصال مرتبط أو غير مملوك');
  const file=bookingStorageBucket().file(path);
  let meta;
  try { [meta]=await file.getMetadata(); } catch(e) { if(e.code===404) return {ok:true,alreadyAbsent:true}; throw e; }
  // Only malformed, unsubmitted files qualify. Valid receipts remain immutable.
  if(await validReceiptFile(file,meta)) fail('لا يمكن إزالة إيصال صالح');
  await file.delete({ifGenerationMatch:meta.generation,ignoreNotFound:true});
  console.info('booking_invalid_receipt_discarded',JSON.stringify({bookingId,bytes:Number(meta.size),generation:String(meta.generation)}));
  return {ok:true};
});
function policy(fn) { try { return fn(); } catch(e) { fail(e.message); } }
function canAdminOrFinance(u) { return u.isAdmin === true || u.canReviewBookingPayments === true; }
function isSuperAdminUser(u) {
  return u && u.isBlocked !== true && u.isAdmin === true && (
    u.isSuperAdmin === true ||
    u.customClaims?.superAdmin === true ||
    u.customClaims?.isSuperAdmin === true
  );
}
// Authoritative backend guard for booking financial actions (confirmPayment,
// rejectPayment, settleRefund, settleOwner, getBookingFinancePreview):
// allows an approved Admin (users/{uid}.isAdmin === true) or an authorized
// finance reviewer. Non-root reviewers/admins remain blocked from self-approving
// or self-settling bookings where they are owner/customer/staff, while the
// Root/Super Admin retains full financial authority even on personally owned venues.
const BOOKING_FINANCE_BLOCKS = {
  admin_or_finance_required: 'هذا الإجراء متاح لحساب الإدارة أو المراجع المالي المعتمد فقط.',
  reviewer_is_venue_staff: 'لا يمكن لموظف لدى صاحب المكان اعتماد أو تسوية حجز يعمل فيه بنفسه.',
  reviewer_is_owner: 'لا يمكن لصاحب المكان اعتماد عربون أو تسوية حجزه بنفسه.',
  reviewer_is_customer: 'لا يمكن للزبون اعتماد عربون أو تسوية حجزه بنفسه.',
};
function bookingFinanceBlock(u, b, staffActive) {
  if (!canAdminOrFinance(u)) return 'admin_or_finance_required';
  const superAdmin = isSuperAdminUser(u);
  if (u.uid === b.ownerId && !superAdmin) return 'reviewer_is_owner';
  if (u.uid === b.customerId && !superAdmin) return 'reviewer_is_customer';
  if (staffActive && !superAdmin) return 'reviewer_is_venue_staff';
  return null;
}
function requireBookingFinanceAuthority(u, b, staffActive) {
  const reason = bookingFinanceBlock(u, b, staffActive);
  if (reason) throw new HttpsError('failed-precondition', BOOKING_FINANCE_BLOCKS[reason], {reason});
}
function nextVersion(b) { return Number.isSafeInteger(b.version) && b.version >= 0 ? b.version + 1 : 1; }
exports.getBookingPaymentAccounts = onCall(async r => { await actor(r); return available((await db.doc(CONFIG).get()).data()); });
// Read-only projection. Uses the same authorization, state guards and money
// helpers as actOnBooking; it never settles or repairs historical records.
exports.getBookingFinancePreview = onCall(async r => {
  const bookingId=id(r.data.bookingId), action=r.data.action;
  if(!['settleOwner','settleRefund'].includes(action)) fail('إجراء غير صالح');
  return db.runTransaction(async tx=>{
    const u=await actor(r,tx), b=(await tx.get(db.doc(`bookings/${bookingId}`))).data();
    if(!b) fail('الحجز غير موجود');
    const venue=(await tx.get(db.doc(`booking_venues/${b.venueId}`))).data();
    const staff=(await tx.get(db.doc(`booking_venue_staff/${b.venueId}_${u.uid}`))).data();
    const staffActive=staff?.ownerId===venue?.ownerId && staff?.scopes?.length>0;
    requireBookingFinanceAuthority(u, b, staffActive);
    let amount, beneficiaryId, reason;
    if(action==='settleOwner'){
      if(b.status!=='completed' || b.ownerSettlementStatus==='settled' || b.refundStatus==='pending') fail('تسوية مستقلة لحجز مكتمل فقط');
      amount=policy(()=>ownerSettlement(b)).ownerSettled;
      beneficiaryId=b.ownerId; reason='completed_booking';
    }else{
      if(b.status!=='cancelled' || b.refundStatus!=='pending') fail('تسوية مالية مستقلة مطلوبة');
      amount=policy(()=>refundSettlement(b));
      beneficiaryId=b.customerId; reason='cancelled_booking_refund';
    }
    if(typeof beneficiaryId!=='string' || !beneficiaryId.trim()) fail('بيانات المستفيد غير مكتملة');
    const beneficiaryName=action==='settleOwner'?b.ownerName:b.customerName;
    return {bookingId,action,amount,currency:'IQD',version:Number.isSafeInteger(b.version)?b.version:0,
      beneficiary:{id:beneficiaryId,name:typeof beneficiaryName==='string' && beneficiaryName.trim()?beneficiaryName:null},reason};
  });
});
exports.setBookingPaymentReviewer = onCall(async r => {
  const uid = id(r.data.userId), ref = db.doc(`users/${uid}`);
  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    if (u.isAdmin !== true) throw new HttpsError('permission-denied','للإدارة فقط');
    const target = (await tx.get(ref)).data();
    if (!target || typeof r.data.enabled !== 'boolean' || r.data.enabled && target.isBlocked) fail('حساب غير صالح');
    if (uid === u.uid) fail('لا يمكن منح أو تعديل صلاحيتك المالية بنفسك');
    tx.update(ref,{canReviewBookingPayments:r.data.enabled,bookingFinanceGrantedBy:u.uid,bookingFinanceUpdatedAt:FieldValue.serverTimestamp()});
    tx.create(db.collection('booking_finance_audit').doc(), {actorUid:u.uid,targetUid:uid,before:target.canReviewBookingPayments === true,after:r.data.enabled,createdAt:FieldValue.serverTimestamp()});
  });
  return {ok:true};
});
function fail(message) { throw new HttpsError('failed-precondition', message); }
function text(v, max = 1000) { if (typeof v !== 'string' || !v.trim() || v.length > max) fail('بيانات غير مكتملة'); return v.trim(); }
function id(v) { const s = text(v, 128); if (s.includes('/')) fail('معرف غير صالح'); return s; }
async function actor(request, tx) {
  if (!request.auth || request.auth.token?.firebase?.sign_in_provider === 'anonymous') throw new HttpsError('unauthenticated', 'سجل الدخول');
  const ref = db.doc(`users/${request.auth.uid}`);
  const user = (await (tx ? tx.get(ref) : ref.get())).data();
  if (!user || user.isBlocked) throw new HttpsError('permission-denied', 'الحساب غير متاح');
  return {...user, uid: request.auth.uid, customClaims: request.auth.token || {}};
}
function person(u) { return {name: text(u.name || u.displayName || u.userName, 200), phone: text(u.phone || u.phoneNumber, 50)}; }
function displayNameOf(u, fallback = 'مستخدم') { const n = String(u?.name || u?.displayName || u?.userName || '').trim().slice(0, 200); return n || fallback; }
exports.setBookingVenueStaff = onCall(async r=>{
  const venueId=id(r.data.venueId), userId=id(r.data.userId), scopes=r.data.scopes;
  if(!Array.isArray(scopes) || scopes.some(s=>!['calendar','bookings','checkin'].includes(s)) || new Set(scopes).size!==scopes.length) fail('صلاحيات غير صالحة');
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), v=(await tx.get(db.doc(`booking_venues/${venueId}`))).data(), target=(await tx.get(db.doc(`users/${userId}`))).data();
    if(!v || v.ownerId!==u.uid || userId===u.uid || !target || target.isBlocked) fail('للمالك وحساب موظف نشط فقط');
    tx.set(db.doc(`booking_venue_staff/${venueId}_${userId}`),{venueId,userId,ownerId:u.uid,scopes,updatedAt:FieldValue.serverTimestamp()});
    tx.create(db.collection('booking_venue_audit').doc(),{venueId,actorUid:u.uid,action:'staff',after:{userId,scopes},createdAt:FieldValue.serverTimestamp()});
  }); return {ok:true};
});
exports.getBookingStaffRequests = onCall(async r=>{
  const u=await actor(r), venueId=id(r.data.venueId);
  const [v,s]=await Promise.all([db.doc(`booking_venues/${venueId}`).get(),db.doc(`booking_venue_staff/${venueId}_${u.uid}`).get()]);
  if(!v.exists || s.data()?.ownerId!==v.data().ownerId || !s.data()?.scopes?.length) fail('صلاحية موظف مطلوبة');
  if(!s.data().scopes.some(k=>['bookings','checkin'].includes(k))) return {bookings:[]};
  const records=await db.collection('bookings').where('venueId','==',venueId).limit(100).get();
  return {bookings:records.docs.map(d=>({id:d.id,venueName:d.data().venueName || '',customerName:d.data().customerName || '',start:d.data().start,end:d.data().end,status:d.data().status}))};
});
exports.sendBookingMessage = onCall(async r=>{
  const bookingId=id(r.data.bookingId), message=text(r.data.message,2000);
  if(/https?:\/\/|<script|porn|xxx|fuck/i.test(message)) fail('نص الرسالة غير مسموح');
  const ref=db.doc(`booking_messages/${bookingId}/messages/${id(r.auth?.uid)}_${id(r.data.requestId)}`);
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), b=(await tx.get(db.doc(`bookings/${bookingId}`))).data();
    if(!b || ![b.customerId,b.ownerId].includes(u.uid)) fail('لأطراف الحجز فقط');
    const other=(await tx.get(db.doc(`users/${u.uid===b.ownerId?b.customerId:b.ownerId}`))).data();
    const existing=await tx.get(ref), rateRef=db.doc(`booking_message_limits/${bookingId}_${u.uid}`), rate=(await tx.get(rateRef)).data();
    if(!other || other.isBlocked) fail('المحادثة غير متاحة');
    if(existing.exists) return;
    if(rate?.lastSentAt>Date.now()-3000) fail('انتظر قليلًا قبل الإرسال');
    tx.create(ref,{bookingId,senderId:u.uid,message,createdAt:FieldValue.serverTimestamp()});
    tx.set(rateRef,{lastSentAt:Date.now()});
  }); return {ok:true};
});
function interval(d, allowPast = false) {
  if (!Number.isSafeInteger(d.start) || !Number.isSafeInteger(d.end) || (!allowPast && d.start < Date.now()) || d.end <= d.start || d.end-d.start > 31*86400000) fail('موعد غير صالح');
  return {start:d.start,end:d.end};
}
exports.saveBookingOffer = onCall(async r=>{
  const venueId=id(r.data.venueId), percent=r.data.percent, until=r.data.until;
  if(!Number.isInteger(percent) || percent<0 || percent>50 || !Number.isSafeInteger(until) || until<Date.now() || until>Date.now()+366*86400000) fail('عرض غير صالح');
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), ref=db.doc(`booking_venues/${venueId}`), v=(await tx.get(ref)).data();
    if(!v || v.ownerId!==u.uid) fail('للمالك فقط');
    const min=v.pricingMode==='hourly'?v.hourlyPrice:v.pricingMode==='shifts'?Math.min(...v.shifts.map(s=>s.price)):v.price;
    const effectiveDep = venueDeposit(v);
    if(!effectiveDep || Math.floor(min*(100-percent)/100)<effectiveDep) fail('السعر بعد الخصم أقل من العربون');
    tx.update(ref,{offer:{percent,until}});
    tx.create(db.collection('booking_venue_audit').doc(),{venueId,actorUid:u.uid,action:'offer',after:{percent,until},createdAt:FieldValue.serverTimestamp()});
  }); return {ok:true};
});
// Availability contains no customer identities, contact details, or receipts.
exports.getBookingAvailability = onCall(async r => {
  const venueId=id(r.data.venueId), range=interval(r.data, true);
  const venue=(await db.doc(`booking_venues/${venueId}`).get()).data();
  if (!venue?.active) fail('المكان غير متاح');
  const [bookings,closures]=await Promise.all([
    db.collection('bookings').where('venueId','==',venueId).get(),
    db.collection('booking_closures').where('venueId','==',venueId).get()
  ]);
  const slots=[];
  for(const s of bookings.docs) { const b=s.data(); if(overlaps(range,b) && (blocks(b,Date.now()) || b.status==='requested')) slots.push({start:b.start,end:b.end,state:['confirmed','arrived','completed'].includes(b.status)?'confirmed':'pending',shiftId:b.pricing?.id || null}); }
  for(const s of closures.docs) { const b=s.data(); if(overlaps(range,b) && b.active) slots.push({start:b.start,end:b.end,state:'unavailable',shiftId:b.shiftId || null}); }
  return {slots,timeZone:'Asia/Baghdad'};
});
exports.saveBookingClosure = onCall(async r => {
  const range=interval(r.data), venueId=id(r.data.venueId);
  const ref=db.doc(`booking_closures/${venueId}_${id(r.data.requestId)}`), venueRef=db.doc(`booking_venues/${venueId}`);
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), venue=(await tx.get(venueRef)).data();
    const staff=(await tx.get(db.doc(`booking_venue_staff/${venueId}_${u.uid}`))).data();
    const owner=venue?(await tx.get(db.doc(`users/${venue.ownerId}`))).data():null;
    if(!owner || owner.isBlocked) fail('المكان غير متاح');
    if (!venue || u.uid!==venue.ownerId && !(staff?.ownerId===venue.ownerId && staff.scopes.includes('calendar'))) fail('صلاحية تقويم مطلوبة');
    const existing=await tx.get(ref);
    if(existing.exists) return;
    const booked=await tx.get(db.collection('bookings').where('venueId','==',venueId));
    if(booked.docs.some(s=>blocks(s.data(),Date.now()) && overlaps(range,s.data()))) fail('يوجد حجز قائم');
    tx.create(ref,{...range,venueId,ownerId:venue.ownerId,createdBy:u.uid,active:true,reason:text(r.data.reason,500),createdAt:FieldValue.serverTimestamp()});
    tx.update(venueRef,{bookingRevision:FieldValue.increment(1)});
    tx.create(db.collection('booking_venue_audit').doc(),{venueId,actorUid:u.uid,action:'close',after:range,createdAt:FieldValue.serverTimestamp()});
  }); return {id:ref.id};
});
exports.reopenBookingClosure = onCall(async r=>{
  const ref=db.doc(`booking_closures/${id(r.data.closureId)}`);
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), c=(await tx.get(ref)).data();
    if(!c) fail('الموعد غير موجود');
    const venueRef=db.doc(`booking_venues/${c.venueId}`), v=(await tx.get(venueRef)).data(), staff=(await tx.get(db.doc(`booking_venue_staff/${c.venueId}_${u.uid}`))).data();
    const owner=v?(await tx.get(db.doc(`users/${v.ownerId}`))).data():null;
    if(!owner || owner.isBlocked) fail('المكان غير متاح');
    if(!v || u.uid!==v.ownerId && !(staff?.ownerId===v.ownerId && staff.scopes.includes('calendar'))) fail('صلاحية تقويم مطلوبة');
    if(!c.active) return;
    tx.update(ref,{active:false,reopenedBy:u.uid,reopenedAt:FieldValue.serverTimestamp()});
    tx.update(venueRef,{bookingRevision:FieldValue.increment(1)});
    tx.create(db.collection('booking_venue_audit').doc(),{venueId:c.venueId,actorUid:u.uid,action:'reopen',after:{closureId:ref.id},createdAt:FieldValue.serverTimestamp()});
  }); return {ok:true};
});
exports.requestBookingOwnershipTransfer = onCall(async r => {
  const venueId=id(r.data.venueId), newOwnerId=id(r.data.newOwnerId);
  const ref=db.doc(`booking_ownership_transfers/${venueId}_${id(r.data.requestId)}`);
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), v=(await tx.get(db.doc(`booking_venues/${venueId}`))).data();
    const target=(await tx.get(db.doc(`users/${newOwnerId}`))).data();
    const old=await tx.get(ref);
    if(!v || v.ownerId!==u.uid || newOwnerId===u.uid || !target || target.isBlocked) fail('طلب نقل غير صالح');
    person(target);
    if(old.exists) return;
    tx.create(ref,{venueId,ownerId:u.uid,newOwnerId,status:'pending_acceptance',reason:text(r.data.reason,1000),createdAt:FieldValue.serverTimestamp()});
  }); return {id:ref.id};
});
exports.actOnBookingOwnershipTransfer = onCall(async r => {
  const ref=db.doc(`booking_ownership_transfers/${id(r.data.transferId)}`);
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), t=(await tx.get(ref)).data();
    if(!t) fail('الطلب غير موجود');
    const venueRef=db.doc(`booking_venues/${t.venueId}`), v=(await tx.get(venueRef)).data();
    const target=(await tx.get(db.doc(`users/${t.newOwnerId}`))).data();
    const source=(await tx.get(db.doc(`users/${t.ownerId}`))).data();
    if(!v || v.ownerId!==t.ownerId || !target || target.isBlocked || !source || source.isBlocked) fail('تغيرت صلاحية الأطراف');
    if(r.data.action==='accept' && u.uid===t.newOwnerId && t.status==='pending_acceptance') {
      tx.update(ref,{status:'pending_admin',acceptedAt:FieldValue.serverTimestamp()});
    } else if(r.data.action==='approve' && u.isAdmin===true && ![t.ownerId,t.newOwnerId].includes(u.uid) && t.status==='pending_admin') {
      const bookings=await tx.get(db.collection('bookings').where('venueId','==',t.venueId));
      if(bookings.docs.some(s=>['requested','held','payment_review','cancel_requested','confirmed','arrived'].includes(s.data().status) || s.data().refundStatus==='pending')) fail('سوّ الحجوزات والاستردادات القائمة قبل النقل');
      tx.update(venueRef,{ownerId:t.newOwnerId,ownerName:person(target).name,bookingRevision:FieldValue.increment(1)});
      tx.update(ref,{status:'approved',reviewedBy:u.uid,reviewedAt:FieldValue.serverTimestamp()});
      tx.create(db.collection('booking_venue_audit').doc(),{venueId:t.venueId,actorUid:u.uid,action:'transfer',before:{ownerId:t.ownerId},after:{ownerId:t.newOwnerId},createdAt:FieldValue.serverTimestamp()});
    } else fail('غير مخول لهذا الإجراء');
  }); return {ok:true};
});
exports.reviewCompletedBooking = onCall(async r=>{
  const bookingId=id(r.data.bookingId), ref=db.doc(`booking_reviews/${bookingId}`);
  if(!Number.isInteger(r.data.rating) || r.data.rating<1 || r.data.rating>5) fail('تقييم غير صالح');
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), b=(await tx.get(db.doc(`bookings/${bookingId}`))).data();
    if(!b || b.customerId!==u.uid || b.status!=='completed') fail('التقييم لحجز مكتمل فقط');
    if((await tx.get(ref)).exists) fail('سبق تقييم الحجز');
    tx.create(ref,{bookingId,venueId:b.venueId,rating:r.data.rating,comment:text(r.data.comment,1000),status:'pending',customerId:u.uid,createdAt:FieldValue.serverTimestamp()});
  }); return {ok:true};
});
exports.issueBookingCheckInCode = onCall(async r=>{
  const bookingId=id(r.data.bookingId), token=randomBytes(32).toString('hex');
  const ref=db.doc(`booking_checkin_codes/${bookingId}`);
  const expiresAt=Date.now()+10*60000;
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), b=(await tx.get(db.doc(`bookings/${bookingId}`))).data();
    if(!b || b.customerId!==u.uid || b.status!=='confirmed') fail('لحجز مؤكد فقط');
    tx.set(ref,{hash:createHash('sha256').update(token).digest('hex'),expiresAt,version:b.version});
  }); return {code:`aqar-booking:${bookingId}:${token}`,expiresAt};
});
exports.submitBookingOwnershipProof = onCall(async r=>{
  const u=await actor(r), venueId=id(r.data.venueId), path=text(r.data.path,512);
  if(!path.startsWith(`booking_ownership_documents/${venueId}/${u.uid}/`) || !/\/[A-Za-z0-9_-]+\.(jpg|png|pdf)$/.test(path)) fail('ملف غير صالح');
  const [meta]=await bookingStorageBucket().file(path).getMetadata();
  if(!['image/jpeg','image/png','application/pdf'].includes(meta.contentType) || Number(meta.size)<=0 || Number(meta.size)>10*1024*1024) fail('ملف غير صالح');
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), v=(await tx.get(db.doc(`booking_venues/${venueId}`))).data();
    if(!v || v.ownerId!==u.uid || !['pending','rejected','needs_revision'].includes(v.verificationStatus || 'pending')) fail('طلب غير صالح');
    tx.set(db.doc(`booking_ownership_proofs/${venueId}`),{venueId,ownerId:u.uid,path,status:'pending',updatedAt:FieldValue.serverTimestamp()});
    tx.update(db.doc(`booking_venues/${venueId}`),{verificationStatus:'pending'});
  }); return {ok:true};
});
exports.submitBookingMedia = onCall(async r=>{
  const u=await actor(r), venueId=id(r.data.venueId), path=text(r.data.path,512);
  if(!path.startsWith(`booking_media/${venueId}/${u.uid}/`) || !/\/[A-Za-z0-9_-]+\.(jpg|png|mp4)$/.test(path)) fail('ملف غير صالح');
  const [meta]=await bookingStorageBucket().file(path).getMetadata();
  const max=meta.contentType==='video/mp4'?50*1024*1024:10*1024*1024;
  if(!['image/jpeg','image/png','video/mp4'].includes(meta.contentType) || Number(meta.size)<=0 || Number(meta.size)>max) fail('حجم أو نوع ملف غير صالح');
  const filename=path.split('/').pop(), ref=db.doc(`booking_media_reviews/${venueId}_${filename}`);
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), v=(await tx.get(db.doc(`booking_venues/${venueId}`))).data();
    if(!v || v.ownerId!==u.uid) fail('للمالك فقط');
    if((await tx.get(ref)).exists) return;
    tx.create(ref,{venueId,ownerId:u.uid,path,type:meta.contentType,status:'pending',createdAt:FieldValue.serverTimestamp()});
  }); return {ok:true};
});
const {
  PENDING_REVIEW_STATUSES,
  isCanonicalVenueMediaPath,
  verifyPendingVenueMediaInStorage,
  selectApprovableVenueMedia,
} = require('./booking_media_approval_guard');
const {
  isBookingVideoPath,
  isPubliclyEligibleBookingVenue,
  buildBookingVenueReelId,
  extractVenueVideoPaths,
  writeBookingVenueReelsInTx,
} = require('./booking_venue_reels_sync');

exports.reviewBookingMedia = onCall(async r=>{
  const preActor = await actor(r);
  if (preActor.isAdmin !== true) {
    throw new HttpsError('permission-denied', 'صلاحية الإدارة مطلوبة لتنفيذ هذا القرار');
  }
  const ref=db.doc(`booking_media_reviews/${id(r.data?.mediaId)}`);
  if (typeof r.data?.approved !== 'boolean') fail('قرار غير صالح');
  const rawReason = typeof r.data?.reason === 'string' ? r.data.reason.trim().slice(0, 1000) : '';
  const approved = r.data.approved===true;
  const isPendingStatus = (status) => {
    const normalized = typeof status === 'string' ? status.trim() : '';
    return PENDING_REVIEW_STATUSES.includes(normalized) || PENDING_REVIEW_STATUSES.includes(normalized.toLowerCase());
  };
  const resolveOwnerUid = (doc) => {
    if (typeof doc?.ownerUid === 'string' && doc.ownerUid.trim()) return doc.ownerUid.trim();
    if (typeof doc?.ownerId === 'string' && doc.ownerId.trim()) return doc.ownerId.trim();
    return '';
  };
  let verifiedPath = null;
  if (approved) {
    const pre = (await ref.get()).data();
    if (!pre) fail('طلب مراجعة الوسائط غير موجود');
    if ([2, 3].includes(pre.schemaVersion)) fail('استخدم مسار مراجعة الوسائط الخارجية لهذا المستند');
    if (!isPendingStatus(pre.status)) fail('طلب الوسائط لم يعد بانتظار المراجعة');
    const preOwner = resolveOwnerUid(pre);
    if (!preOwner || !isCanonicalVenueMediaPath(pre, ref.id, pre.venueId, preOwner)) {
      fail('مسار الملف غير صالح');
    }
    const [fileExists] = await bookingStorageBucket().file(pre.path).exists();
    if (!fileExists) fail('ملف الوسائط غير موجود في التخزين');
    verifiedPath = pre.path;
  }
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), m=(await tx.get(ref)).data();
    if (u.isAdmin !== true) fail('صلاحية الإدارة مطلوبة لتنفيذ هذا القرار');
    if (!m) fail('طلب مراجعة الوسائط غير موجود');
    if ([2, 3].includes(m.schemaVersion)) fail('استخدم مسار مراجعة الوسائط الخارجية لهذا المستند');
    if (!isPendingStatus(m.status)) fail('طلب الوسائط لم يعد بانتظار المراجعة');
    const mediaOwnerUid = resolveOwnerUid(m);
    if (!mediaOwnerUid) fail('بيانات مالك الوسائط غير مكتملة');
    if (mediaOwnerUid === u.uid) fail('مراجعة إدارية مستقلة مطلوبة: لا يمكن للمسؤول اعتماد وسائط مكان يملكه بنفسه');
    if (approved && m.path !== verifiedPath) fail('مسار الملف تغير أثناء المراجعة');
    const venueRef=db.doc(`booking_venues/${m.venueId}`), v=(await tx.get(venueRef)).data();
    const owner=(await tx.get(db.doc(`users/${mediaOwnerUid}`))).data();
    if (approved && (!owner || owner.isBlocked)) fail('المالك غير متاح');
    if(!v || v.ownerId!==mediaOwnerUid || ((v.mediaPaths || []).length>=20 && approved)) fail('تغير المالك أو تجاوز حد 20 ملفًا');
    const shouldAutoCreateReel =
      approved &&
      isBookingVideoPath(m.path) &&
      isPubliclyEligibleBookingVenue(v);
    const existingReelSnaps = new Map();
    if (shouldAutoCreateReel) {
      const reelId = buildBookingVenueReelId(m.venueId, m.path);
      existingReelSnaps.set(reelId, await tx.get(db.doc(`booking_reels/${reelId}`)));
    }
    tx.update(ref,{
      status:approved?'approved':'rejected',
      reviewDecision:approved?'approved':'rejected',
      rejectionReason:approved?FieldValue.delete():(rawReason || 'لم تستوفِ الوسائط شروط النشر'),
      reviewedBy:u.uid,
      reviewedAt:FieldValue.serverTimestamp(),
    });
    if(approved) tx.update(venueRef,{mediaPaths:FieldValue.arrayUnion(m.path)});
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
        mediaIdByPath: { [m.path]: ref.id },
        FieldValueImpl: FieldValue,
      });
    }
    tx.create(db.collection('booking_venue_audit').doc(),{venueId:m.venueId,actorUid:u.uid,action:'reviewMedia',after:{path:m.path,approved,reason:rawReason || null},createdAt:FieldValue.serverTimestamp()});
    if(mediaOwnerUid) {
      const venueTitle = v?.name ? ` (${v.name})` : '';
      tx.create(db.collection('notifications').doc(),{
        userId:mediaOwnerUid,
        type:'booking_media_review',
        target:'user',
        deliveryType:'external',
        venueId:m.venueId,
        mediaId:ref.id,
        title:approved?'تمت الموافقة على وسائط مكانك':'تم رفض وسائط مكانك',
        message:approved
          ? `تمت الموافقة على الوسائط الجديدة لمكانك${venueTitle} وأصبحت منشورة.`
          : `تم رفض الوسائط الجديدة لمكانك${venueTitle}${rawReason ? `: ${rawReason}` : '.'}`,
        isRead:false,
        readBy:[],
        createdAt:FieldValue.serverTimestamp(),
      });
    }
  }); return {ok:true};
});
exports.reviewBookingOwnershipProof = onCall(async r=>{
  const preActor = await actor(r);
  if (preActor.isAdmin !== true) {
    throw new HttpsError('permission-denied', 'صلاحية الإدارة مطلوبة لتنفيذ هذا القرار');
  }
  const venueId=id(r.data?.venueId), ref=db.doc(`booking_ownership_proofs/${venueId}`), venueRef=db.doc(`booking_venues/${venueId}`);
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), proof=(await tx.get(ref)).data(), v=(await tx.get(venueRef)).data();
    if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'صلاحية الإدارة مطلوبة لتنفيذ هذا القرار');
    if (!v || !proof || proof.ownerId !== v.ownerId || proof.status !== 'pending') fail('طلب إثبات الملكية غير صالح أو لم يعد معلقاً');
    const ownerUid = (typeof v.ownerUid === 'string' && v.ownerUid.trim()) ? v.ownerUid.trim() : (typeof v.ownerId === 'string' ? v.ownerId.trim() : '');
    if (!ownerUid) fail('بيانات مالك المكان غير مكتملة');
    if (u.uid === ownerUid) fail('مراجعة إدارية مستقلة مطلوبة: لا يمكن للمسؤول اعتماد إثبات ملكية مكان يملكه بنفسه');
    const status=r.data.approved===true?'verified':'rejected';
    tx.update(ref,{status,reviewedBy:u.uid,reason:text(r.data.reason,1000),reviewedAt:FieldValue.serverTimestamp()});
    tx.update(venueRef,{verificationStatus:status});
    tx.create(db.collection('booking_venue_audit').doc(),{venueId,actorUid:u.uid,action:'verifyOwnership',after:{status},createdAt:FieldValue.serverTimestamp()});
  }); return {ok:true};
});

exports.approveBookingVenue = onCall(async r => {
  const preActor = await actor(r);
  if (preActor.isAdmin !== true) {
    throw new HttpsError('permission-denied', 'صلاحية الإدارة مطلوبة لتنفيذ هذا القرار');
  }
  const venueId = id(r.data?.venueId);
  const shouldPublish = r.data.publish !== false;
  const overrideReason = r.data.overrideReason ? text(r.data.overrideReason, 1000) : null;
  const reason = r.data.reason
    ? text(r.data.reason, 1000)
    : (shouldPublish ? 'اعتماد إداري وتفعيل نشر المكان' : 'اعتماد إداري للمكان دون نشر فوري');
  const venueRef = db.doc(`booking_venues/${venueId}`);
  const proofRef = db.doc(`booking_ownership_proofs/${venueId}`);
  const shouldApprovePendingMedia = r.data.approvePendingMedia !== false;

  // Verify actual Storage object existence OUTSIDE the Firestore transaction
  // (Firestore transactions cannot perform Storage I/O). Inside the transaction
  // below, we re-read the docs and only approve items whose path matches this
  // pre-verified Storage map and still satisfies canonical/owner/status rules.
  let verifiedStoragePaths = new Map();
  if (shouldApprovePendingMedia) {
    const preVenue = (await venueRef.get()).data();
    if (preVenue && preVenue.ownerId) {
      const preMediaSnap = await db.collection('booking_media_reviews').where('venueId', '==', venueId).get();
      verifiedStoragePaths = await verifyPendingVenueMediaInStorage({
        docs: preMediaSnap.docs,
        venueId,
        ownerId: preVenue.ownerId,
        fileExistsFn: async (storagePath) => {
          const [exists] = await bookingStorageBucket().file(storagePath).exists();
          return exists === true;
        },
      });
    }
  }

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'للإدارة فقط');
    const vSnap = await tx.get(venueRef);
    if (!vSnap.exists) fail('المكان غير موجود');
    const v = vSnap.data();
    const venueOwnerUid = (typeof v.ownerUid === 'string' && v.ownerUid.trim())
      ? v.ownerUid.trim()
      : (typeof v.ownerId === 'string' ? v.ownerId.trim() : '');
    if (!venueOwnerUid) {
      fail('بيانات مالك المكان غير مكتملة');
    }
    if (u.uid === venueOwnerUid) {
      fail('مراجعة إدارية مستقلة مطلوبة: لا يمكن للمسؤول اعتماد مكان أو وسائط يملكها بنفسه');
    }

    if (v.verificationStatus === 'verified' && v.active === shouldPublish && !overrideReason) {
      fail('المكان في نفس الحالة المطلوبة مسبقاً؛ يلزم ذكر سبب إعادة الاعتماد (overrideReason)');
    }

    const proofSnap = await tx.get(proofRef);
    const shouldVerifyPendingProof =
      proofSnap.exists && proofSnap.data()?.status === 'pending';

    const previousStatus = {
      verificationStatus: v.verificationStatus || null,
      active: v.active === true,
      reviewedBy: v.reviewedBy || null,
      reviewedAt: v.reviewedAt || null,
    };

    const pendingMediaSnap = shouldApprovePendingMedia
      ? await tx.get(db.collection('booking_media_reviews').where('venueId', '==', venueId))
      : null;
    const { approvedDocIds, approvedMediaPaths } = pendingMediaSnap
      ? selectApprovableVenueMedia({
          docs: pendingMediaSnap.docs,
          venueId,
          ownerId: v.ownerId,
          existingMediaPaths: v.mediaPaths,
          verifiedStoragePaths,
          maxFiles: 20,
        })
      : { approvedDocIds: [], approvedMediaPaths: [] };

    const combinedMediaPaths = [
      ...(Array.isArray(v.mediaPaths) ? v.mediaPaths : []),
      ...approvedMediaPaths,
    ];
    const approvedVideoPaths = shouldPublish
      ? extractVenueVideoPaths(combinedMediaPaths)
      : [];
    const existingReelSnaps = new Map();
    if (approvedVideoPaths.length > 0) {
      for (const videoPath of approvedVideoPaths) {
        const reelId = buildBookingVenueReelId(venueId, videoPath);
        existingReelSnaps.set(
          reelId,
          await tx.get(db.doc(`booking_reels/${reelId}`))
        );
      }
    }

    // All Firestore transaction reads are complete; execute writes below.
    if (shouldVerifyPendingProof) {
      tx.update(proofRef, {
        status: 'verified',
        reviewedBy: u.uid,
        reason,
        reviewedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    if (pendingMediaSnap && approvedDocIds.length > 0) {
      const approvedSet = new Set(approvedDocIds);
      for (const mDoc of pendingMediaSnap.docs) {
        if (!approvedSet.has(mDoc.id)) continue;
        tx.update(mDoc.ref, {
          status: 'approved',
          reviewDecision: 'approved',
          reviewedBy: u.uid,
          reviewedAt: FieldValue.serverTimestamp(),
        });
      }
    }

    const venueUpdate = {
      verificationStatus: 'verified',
      active: shouldPublish,
      reviewedBy: u.uid,
      reviewedAt: FieldValue.serverTimestamp(),
      verifiedBy: u.uid,
      verifiedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
      bookingRevision: FieldValue.increment(1),
    };
    if (approvedMediaPaths.length > 0) {
      venueUpdate.mediaPaths = FieldValue.arrayUnion(...approvedMediaPaths);
    }
    tx.update(venueRef, venueUpdate);

    if (approvedVideoPaths.length > 0) {
      const nextVenueData = {
        ...v,
        verificationStatus: 'verified',
        active: shouldPublish,
        mediaPaths: combinedMediaPaths,
      };
      writeBookingVenueReelsInTx({
        tx,
        db,
        venueId,
        venueData: nextVenueData,
        videoPaths: approvedVideoPaths,
        allMediaPaths: combinedMediaPaths,
        existingSnapsByReelId: existingReelSnaps,
        FieldValueImpl: FieldValue,
      });
    }

    if (v.ownerId) {
      const venueTitle = v.name ? ` (${v.name})` : '';
      tx.create(db.collection('notifications').doc(), {
        userId: v.ownerId,
        type: 'booking_venue_approved',
        target: 'user',
        deliveryType: 'external',
        venueId,
        title: 'تمت الموافقة على مكانك',
        message: approvedMediaPaths.length > 0
          ? `تم اعتماد مكانك${venueTitle} ونشر ${approvedMediaPaths.length} من الوسائط المرفقة.`
          : `تم اعتماد مكانك${venueTitle} بنجاح.`,
        isRead: false,
        readBy: [],
        createdAt: FieldValue.serverTimestamp(),
      });
    }

    tx.create(db.collection('booking_venue_audit').doc(), {
      venueId,
      actorUid: u.uid,
      action: shouldPublish ? 'approveVenue' : 'approveVenueOnly',
      before: previousStatus,
      after: {
        verificationStatus: 'verified',
        active: shouldPublish,
      },
      reason,
      overrideReason,
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true, venueId, active: shouldPublish };
});

exports.setBookingVenueActive = onCall(async r => {
  const venueId = id(r.data.venueId);
  const active = r.data.active === true;
  const reason = r.data.reason ? text(r.data.reason, 1000) : (active ? 'تفعيل نشر المكان' : 'إيقاف نشر المكان');
  const venueRef = db.doc(`booking_venues/${venueId}`);

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'للإدارة فقط');
    const vSnap = await tx.get(venueRef);
    if (!vSnap.exists) fail('المكان غير موجود');
    const v = vSnap.data();
    if (active && ['pending', 'rejected', 'needs_revision'].includes(v.verificationStatus || 'pending')) {
      fail('وثّق الملكية قبل تفعيل نشر المكان');
    }

    tx.update(venueRef, {
      active,
      updatedAt: FieldValue.serverTimestamp(),
      bookingRevision: FieldValue.increment(1),
    });

    tx.create(db.collection('booking_venue_audit').doc(), {
      venueId,
      actorUid: u.uid,
      action: active ? 'activateVenue' : 'deactivateVenue',
      before: { active: v.active === true },
      after: { active },
      reason,
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true, venueId, active };
});

exports.rejectBookingVenue = onCall(async r => {
  const venueId = id(r.data.venueId);
  const reason = text(r.data.reason, 1000);
  if (!reason) fail('سبب الرفض مطلوب');
  const venueRef = db.doc(`booking_venues/${venueId}`);

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'للإدارة فقط');
    const vSnap = await tx.get(venueRef);
    if (!vSnap.exists) fail('المكان غير موجود');
    const v = vSnap.data();

    tx.update(venueRef, {
      verificationStatus: 'rejected',
      rejectReason: reason,
      active: false,
      reviewedBy: u.uid,
      reviewedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
      bookingRevision: FieldValue.increment(1),
    });

    tx.create(db.collection('booking_venue_audit').doc(), {
      venueId,
      actorUid: u.uid,
      action: 'rejectVenue',
      before: {
        verificationStatus: v.verificationStatus || null,
        active: v.active === true,
      },
      after: {
        verificationStatus: 'rejected',
        active: false,
      },
      reason,
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true, venueId, verificationStatus: 'rejected', active: false };
});

exports.returnBookingVenueForRevision = onCall(async r => {
  const venueId = id(r.data.venueId);
  const reason = text(r.data.reason, 1000);
  if (!reason) fail('سبب الإعادة للتعديل مطلوب');
  const venueRef = db.doc(`booking_venues/${venueId}`);

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'للإدارة فقط');
    const vSnap = await tx.get(venueRef);
    if (!vSnap.exists) fail('المكان غير موجود');
    const v = vSnap.data();

    tx.update(venueRef, {
      verificationStatus: 'needs_revision',
      revisionReason: reason,
      active: false,
      reviewedBy: u.uid,
      reviewedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
      bookingRevision: FieldValue.increment(1),
    });

    tx.create(db.collection('booking_venue_audit').doc(), {
      venueId,
      actorUid: u.uid,
      action: 'returnVenueForRevision',
      before: {
        verificationStatus: v.verificationStatus || null,
        active: v.active === true,
      },
      after: {
        verificationStatus: 'needs_revision',
        active: false,
      },
      reason,
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true, venueId, verificationStatus: 'needs_revision', active: false };
});

exports.setPlatformBookingKillSwitch = onCall(async r => {
  if (!r.data || typeof r.data.enabled !== 'boolean') {
    throw new HttpsError('invalid-argument', 'يجب تحديد حالة التشغيل بقيمة منطقية صالحة (true أو false)');
  }
  const enabled = r.data.enabled;
  const maintenanceMessage = r.data.maintenanceMessage
    ? text(r.data.maintenanceMessage, 1000)
    : 'خدمة الحجوزات متوقفة مؤقتاً لأعمال الصيانة والتحديث';
  const reason = r.data.reason
    ? text(r.data.reason, 1000)
    : (enabled ? 'إعادة تشغيل منصة الحجوزات' : 'إيقاف منصة الحجوزات بالقاطع المركزي');
  const ctrlRef = db.doc('booking_settings/platform_controls');

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'للإدارة فقط');
    const snap = await tx.get(ctrlRef);
    const prev = snap.exists ? snap.data() : { isBookingsEnabled: true };

    const payload = {
      isBookingsEnabled: enabled,
      maintenanceMessage,
      updatedAt: FieldValue.serverTimestamp(),
      updatedBy: u.uid,
    };
    if (!enabled) {
      payload.disabledAt = FieldValue.serverTimestamp();
      payload.disabledBy = u.uid;
    } else {
      payload.disabledAt = null;
      payload.disabledBy = null;
    }

    if (snap.exists) {
      tx.update(ctrlRef, payload);
    } else {
      tx.create(ctrlRef, payload);
    }

    tx.create(db.collection('booking_platform_audit').doc(), {
      actorUid: u.uid,
      action: enabled ? 'enablePlatformBookings' : 'disablePlatformBookings',
      before: { isBookingsEnabled: prev.isBookingsEnabled !== false },
      after: { isBookingsEnabled: enabled },
      reason,
      maintenanceMessage,
      createdAt: FieldValue.serverTimestamp(),
    });
  });

  return { ok: true, isBookingsEnabled: enabled, maintenanceMessage };
});

exports.setVenueFeatured = onCall(async r => {
  const venueId = id(r.data.venueId);
  const isFeatured = r.data.isFeatured === true;
  const priority = Number.isSafeInteger(r.data.priority) && r.data.priority >= 0 && r.data.priority <= 1000 ? r.data.priority : (isFeatured ? 10 : 0);
  const featuredUntil = Number.isSafeInteger(r.data.featuredUntil) && r.data.featuredUntil > Date.now() ? r.data.featuredUntil : null;
  const reason = r.data.reason ? text(r.data.reason, 1000) : (isFeatured ? 'تمييز المكان' : 'إلغاء تمييز المكان');
  const venueRef = db.doc(`booking_venues/${venueId}`);

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'للإدارة فقط');
    const vSnap = await tx.get(venueRef);
    if (!vSnap.exists) fail('المكان غير موجود');
    const v = vSnap.data();

    const previousFeatured = {
      isFeatured: v.isFeatured === true || v.featured === true,
      featuredPriority: v.featuredPriority || 0,
      featuredUntil: v.featuredUntil || null,
    };

    tx.update(venueRef, {
      isFeatured,
      featured: isFeatured,
      featuredPriority: priority,
      featuredUntil,
      featuredSetBy: u.uid,
      featuredSetAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
      bookingRevision: FieldValue.increment(1),
    });

    tx.create(db.collection('booking_venue_audit').doc(), {
      venueId,
      actorUid: u.uid,
      action: isFeatured ? 'featureVenue' : 'unfeatureVenue',
      before: previousFeatured,
      after: {
        isFeatured,
        featuredPriority: priority,
        featuredUntil,
      },
      reason,
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true, venueId, isFeatured };
});

async function resolveCategoryDeposit(tx, category) {
  if (!category || typeof category !== 'string') return null;
  const readCatDeposit = (catData) => {
    const conf = catData && catData[category];
    if (conf && Number.isSafeInteger(conf.deposit) && conf.deposit > 0) return conf.deposit;
    if (Number.isSafeInteger(conf) && conf > 0) return conf;
    return null;
  };
  const pubCatDoc = await tx.get(db.doc('settings/booking_categories_public'));
  if (pubCatDoc.exists) {
    const v = readCatDeposit(pubCatDoc.data());
    if (v) return v;
  }
  const catDoc = await tx.get(db.doc('settings/booking_categories'));
  if (catDoc.exists) {
    const v = readCatDeposit(catDoc.data());
    if (v) return v;
  }
  const payDoc = await tx.get(db.doc('settings/payment_configuration'));
  if (payDoc.exists) {
    const conf = payDoc.data()?.categoryDeposits?.[category];
    if (Number.isSafeInteger(conf) && conf > 0) return conf;
  }
  return null;
}

exports.rescheduleBooking = onCall(async r => {
  const bookingId = id(r.data.bookingId);
  const newStart = Number(r.data.start);
  const newEnd = Number(r.data.end);
  const reason = text(r.data.reason, 1000);
  const requestedShiftId = typeof r.data.shiftId === 'string' && r.data.shiftId.trim()
    ? r.data.shiftId.trim()
    : null;
  const now = Date.now();
  if (!Number.isSafeInteger(newStart) || !Number.isSafeInteger(newEnd) || newStart <= now || newEnd <= newStart || newEnd - newStart > 31 * 86400000) {
    fail('موعد إعادة الجدولة غير صالح');
  }

  const ref = db.doc(`bookings/${bookingId}`);
  let resultPayload = { ok: true, bookingId, start: newStart, end: newEnd };
  await db.runTransaction(async tx => {
    const platformDoc = await tx.get(db.doc('booking_settings/platform_controls'));
    if (platformDoc.exists) {
      const pData = platformDoc.data();
      if (pData && pData.isBookingsEnabled === false) {
        throw new HttpsError('failed-precondition', pData.maintenanceMessage || 'خدمة الحجوزات متوقفة مؤقتاً لأعمال الصيانة والتحديث');
      }
    }
    const u = await actor(r, tx);
    const bSnap = await tx.get(ref);
    if (!bSnap.exists) fail('الحجز غير موجود');
    const b = bSnap.data();

    const isParty = [b.customerId, b.ownerId].includes(u.uid);
    if (!u.isAdmin && !isParty) fail('غير مصرح لك بإعادة جدولة هذا الحجز');
    if (!['requested', 'held', 'payment_review', 'confirmed'].includes(b.status)) {
      fail('لا يمكن إعادة جدولة حجز مكتمل أو ملغى');
    }
    if (b.status === 'held' && (!Number.isSafeInteger(b.holdUntil) || b.holdUntil <= now)) {
      fail('انتهت مهلة هذا الحجز ولا يمكن إعادة جدولته');
    }

    const existingShiftId = b.shiftId || b.pricing?.id || b.pricing?.kind || null;
    const targetShiftId = requestedShiftId || existingShiftId;

    // Idempotent retry: identical schedule & shift returns cleanly without duplicate audit/notifications.
    if (b.start === newStart && b.end === newEnd && (!requestedShiftId || targetShiftId === existingShiftId)) {
      resultPayload = {
        ok: true,
        idempotent: true,
        bookingId,
        start: b.start,
        end: b.end,
        total: b.total,
        remaining: b.remaining,
        priceDelta: 0,
      };
      return;
    }

    const venueRef = db.doc(`booking_venues/${b.venueId}`);
    const venue = (await tx.get(venueRef)).data();
    if (!venue) fail('المكان غير موجود');
    if (venue.active !== true && u.isAdmin !== true) {
      fail('هذا المكان غير متاح لإعادة الجدولة حالياً');
    }

    const closures = await tx.get(db.collection('booking_closures').where('venueId', '==', b.venueId));
    if (closures.docs.some(s => s.data().active && overlaps({ start: newStart, end: newEnd }, s.data()))) {
      fail('الموعد الجديد يتعارض مع إغلاق مسجل للمكان');
    }

    const occupied = await tx.get(db.collection('bookings').where('venueId', '==', b.venueId));
    if (occupied.docs.some(s => s.id !== bookingId && blocks(s.data(), now) && overlaps({ start: newStart, end: newEnd }, s.data()))) {
      fail('الموعد الجديد محجوز بالفعل');
    }

    // Preserve historical approved deposit on this booking when recalculating total for the new slot.
    const historicalDeposit = Number.isSafeInteger(b.deposit) && b.deposit > 0
      ? b.deposit
      : policy(() => venueDeposit(venue));
    const pricedVenue = venue.pricing && venue.pricing.version === 2
      ? { ...venue, deposit: historicalDeposit, pricing: { ...venue.pricing, deposit: historicalDeposit } }
      : { ...venue, deposit: historicalDeposit };

    const priced = policy(() => quote(pricedVenue, {
      ...b,
      ...(targetShiftId ? { shiftId: targetShiftId, kind: targetShiftId } : {}),
      start: newStart,
      end: newEnd,
    }));

    const oldTotal = Number.isSafeInteger(b.total) ? b.total : priced.total;
    const newTotal = priced.total;
    const paid = Number.isSafeInteger(b.paid) && b.paid >= 0 ? b.paid : 0;
    const priceDelta = newTotal - oldTotal;
    const newRemaining = Math.max(0, newTotal - paid);
    const rescheduleCreditDue = paid > newTotal ? paid - newTotal : 0;
    const nextVer = nextVersion(b);

    const previousSchedule = {
      start: b.start,
      end: b.end,
      total: oldTotal,
      remaining: b.remaining,
      deposit: b.deposit,
      paid,
      pricing: b.pricing || null,
      shiftId: existingShiftId,
    };

    const afterSchedule = {
      start: newStart,
      end: newEnd,
      total: newTotal,
      remaining: newRemaining,
      deposit: b.deposit,
      paid,
      pricing: priced.pricing,
      shiftId: targetShiftId,
      priceDelta,
      rescheduleCreditDue,
    };

    tx.update(ref, {
      start: newStart,
      end: newEnd,
      total: newTotal,
      remaining: newRemaining,
      pricing: priced.pricing,
      ...(targetShiftId ? { shiftId: targetShiftId } : {}),
      rescheduleCreditDue,
      lastReschedule: {
        previousTotal: oldTotal,
        newTotal,
        priceDelta,
        rescheduleCreditDue,
        reason,
        actorUid: u.uid,
        at: now,
      },
      version: nextVer,
      updatedAt: FieldValue.serverTimestamp(),
    });

    // Serialize concurrent schedule mutations on this venue via bookingRevision.
    tx.update(venueRef, { bookingRevision: FieldValue.increment(1) });

    tx.create(db.collection('booking_action_audit').doc(), {
      bookingId,
      actorUid: u.uid,
      action: 'reschedule',
      version: nextVer,
      before: previousSchedule,
      after: afterSchedule,
      reason,
      createdAt: FieldValue.serverTimestamp(),
    });

    // Deterministic idempotent notifications to affected parties (excluding actor).
    const notifyTargets = [...new Set([b.customerId, b.ownerId].filter(uid => uid && uid !== u.uid))];
    for (const recipientUid of notifyTargets) {
      const notifId = `booking_reschedule_${bookingId}_v${nextVer}_${recipientUid}`;
      tx.set(db.doc(`notifications/${notifId}`), {
        userId: recipientUid,
        type: 'booking',
        bookingId,
        venueId: b.venueId,
        target: 'user',
        title: 'تمت إعادة جدولة الحجز',
        message: priceDelta > 0
          ? `تم تعديل موعد الحجز لـ ${b.venueName || 'المكان'} (فرق السعر +${priceDelta} د.ع).`
          : priceDelta < 0
            ? `تم تعديل موعد الحجز لـ ${b.venueName || 'المكان'} (فرق السعر ${priceDelta} د.ع).`
            : `تم تعديل موعد الحجز لـ ${b.venueName || 'المكان'}.`,
        isRead: false,
        createdAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }

    resultPayload = {
      ok: true,
      bookingId,
      start: newStart,
      end: newEnd,
      total: newTotal,
      remaining: newRemaining,
      deposit: b.deposit,
      paid,
      priceDelta,
      rescheduleCreditDue,
    };
  });
  return resultPayload;
});

exports.addBookingAdminNote = onCall(async r => {
  const bookingId = id(r.data.bookingId);
  const noteText = text(r.data.note, 2000);
  const ref = db.doc(`bookings/${bookingId}`);

  let noteId;
  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'للإدارة فقط');
    const bSnap = await tx.get(ref);
    if (!bSnap.exists) fail('الحجز غير موجود');

    const noteRef = db.collection(`bookings/${bookingId}/admin_notes`).doc();
    noteId = noteRef.id;

    const entry = {
      id: noteId,
      bookingId,
      adminUid: u.uid,
      adminName: displayNameOf(u, 'الإدارة'),
      note: noteText,
      createdAt: Date.now(),
    };

    tx.set(noteRef, entry);

    tx.update(ref, {
      updatedAt: FieldValue.serverTimestamp(),
    });

    tx.create(db.collection('booking_action_audit').doc(), {
      bookingId,
      actorUid: u.uid,
      action: 'adminNote',
      after: { noteId, note: noteText },
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true, bookingId, noteId };
});

exports.addBookingFinanceNote = onCall(async r => {
  const bookingId = id(r.data.bookingId);
  const noteText = text(r.data.note, 2000);
  const ref = db.doc(`bookings/${bookingId}`);

  let noteId;
  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    const bSnap = await tx.get(ref);
    if (!bSnap.exists) fail('الحجز غير موجود');
    const b = bSnap.data();
    const venue = (await tx.get(db.doc(`booking_venues/${b.venueId}`))).data();
    const staff = (await tx.get(db.doc(`booking_venue_staff/${b.venueId}_${u.uid}`))).data();
    const staffActive = staff?.ownerId === venue?.ownerId && staff?.scopes?.length > 0;
    requireBookingFinanceAuthority(u, b, staffActive);

    const noteRef = db.collection(`bookings/${bookingId}/finance_notes`).doc();
    noteId = noteRef.id;

    const entry = {
      id: noteId,
      bookingId,
      reviewerUid: u.uid,
      reviewerName: displayNameOf(u, u.isAdmin === true ? 'الإدارة' : 'المراجع المالي'),
      reviewerRole: u.isAdmin === true ? 'admin' : 'finance_reviewer',
      note: noteText,
      createdAt: Date.now(),
    };

    tx.set(noteRef, entry);
    tx.update(ref, {
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.create(db.collection('booking_action_audit').doc(), {
      bookingId,
      actorUid: u.uid,
      action: 'financeNote',
      after: { noteId, note: noteText, reviewerRole: entry.reviewerRole },
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true, bookingId, noteId };
});

exports.migrateLegacyBookingAdminNotes = onCall(async r => {
  const dryRun = r.data.dryRun !== false; // defaults to true for safety
  const targetBookingId = r.data.bookingId ? id(r.data.bookingId) : null;

  const u = await actor(r);
  if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'للإدارة فقط');

  const results = [];
  let totalMigratedNotes = 0;

  // 1. Gather target bookings
  let bookingDocs = [];
  if (targetBookingId) {
    const snap = await db.doc(`bookings/${targetBookingId}`).get();
    if (snap.exists) bookingDocs.push(snap);
  } else {
    const querySnap = await db.collection('bookings').where('adminNotes', '!=', null).get();
    bookingDocs = querySnap.docs;
  }

  for (const bDoc of bookingDocs) {
    const bId = bDoc.id;
    const bData = bDoc.data();
    const rawNotes = bData.adminNotes;
    if (!Array.isArray(rawNotes) || rawNotes.length === 0) continue;

    const bookingResult = {
      bookingId: bId,
      initialNotesCount: rawNotes.length,
      migratedCount: 0,
      verified: false,
      dryRun
    };

    const notesToMigrate = rawNotes.map(n => {
      const textVal = typeof n.note === 'string' ? n.note : '';
      const createdVal = Number.isSafeInteger(n.createdAt) ? n.createdAt : Date.now();
      const adminUidVal = typeof n.adminUid === 'string' ? n.adminUid : u.uid;
      const adminNameVal = typeof n.adminName === 'string' ? n.adminName : displayNameOf(u, 'المشرف');

      const hashId = createHash('sha256')
        .update(`${bId}_${textVal}_${createdVal}`)
        .digest('hex')
        .slice(0, 16);
      const noteDocId = `migrated_${hashId}`;

      return {
        id: noteDocId,
        bookingId: bId,
        adminUid: adminUidVal,
        adminName: adminNameVal,
        note: textVal,
        createdAt: createdVal,
        migratedFromLegacy: true,
        migratedAt: Date.now()
      };
    });

    if (!dryRun) {
      await db.runTransaction(async tx => {
        for (const item of notesToMigrate) {
          const subNoteRef = db.doc(`bookings/${bId}/admin_notes/${item.id}`);
          tx.set(subNoteRef, item, { merge: true });
        }

        const subNotesSnap = await tx.get(db.collection(`bookings/${bId}/admin_notes`));
        if (subNotesSnap.docs.length < rawNotes.length) {
          throw new Error(`فشل التحقق من تطابق السجلات قبل الحذف للحجز ${bId}`);
        }

        tx.update(bDoc.ref, {
          adminNotes: FieldValue.delete(),
          adminNotesMigratedAt: FieldValue.serverTimestamp(),
          adminNotesMigratedCount: rawNotes.length,
          updatedAt: FieldValue.serverTimestamp()
        });

        tx.create(db.collection('booking_action_audit').doc(), {
          bookingId: bId,
          actorUid: u.uid,
          action: 'migrateAdminNotes',
          after: { count: rawNotes.length, verified: true },
          createdAt: FieldValue.serverTimestamp()
        });
      });
    }

    bookingResult.migratedCount = notesToMigrate.length;
    bookingResult.verified = true;
    totalMigratedNotes += notesToMigrate.length;
    results.push(bookingResult);
  }

  return {
    ok: true,
    scannedBookings: bookingDocs.length,
    bookingsWithNotes: results.length,
    totalMigratedNotes,
    dryRun,
    results
  };
});

exports.deleteBookingAdminNote = onCall(async r => {
  const bookingId = id(r.data.bookingId);
  const noteId = id(r.data.noteId);
  const noteRef = db.doc(`bookings/${bookingId}/admin_notes/${noteId}`);

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'للإدارة فقط');
    const nSnap = await tx.get(noteRef);
    if (!nSnap.exists) fail('الملاحظة غير موجودة');

    tx.delete(noteRef);

    tx.create(db.collection('booking_action_audit').doc(), {
      bookingId,
      actorUid: u.uid,
      action: 'deleteAdminNote',
      after: { noteId },
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true, bookingId, noteId };
});

exports.verifyBookingCheckInCode = onCall(async r=>{
  const parts=text(r.data.code,400).split(':');
  if(parts.length!==3 || parts[0]!=='aqar-booking' || !/^[a-f0-9]{64}$/.test(parts[2])) fail('رمز غير صالح');
  const ref=db.doc(`bookings/${id(parts[1])}`), codeRef=db.doc(`booking_checkin_codes/${ref.id}`);
  if(r.data.bookingId != null && id(r.data.bookingId)!==ref.id) fail('الرمز لحجز آخر');
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), b=(await tx.get(ref)).data(), code=(await tx.get(codeRef)).data();
    if(!b) fail('الحجز غير موجود');
    const venue=(await tx.get(db.doc(`booking_venues/${b.venueId}`))).data();
    const owner=(await tx.get(db.doc(`users/${b.ownerId}`))).data();
    const staff=(await tx.get(db.doc(`booking_venue_staff/${b.venueId}_${u.uid}`))).data();
    const allowed=b.ownerId===u.uid || (venue?.ownerId===b.ownerId && staff?.ownerId===b.ownerId && staff.scopes?.includes('checkin'));
    if(!owner || owner.isBlocked || !allowed) fail('الرمز منتهي أو غير مخول');
    if(b.status==='arrived') throw new HttpsError('failed-precondition','تم تسجيل الوصول مسبقًا، ولا يمكن استخدام هذا الرمز مرة أخرى',{reason:'already-checked-in'});
    if(b.status!=='confirmed' || !code || code.version!==b.version || code.expiresAt<=Date.now() || code.hash!==createHash('sha256').update(parts[2]).digest('hex') || Date.now()<b.start || Date.now()>=b.end) fail('الرمز منتهي أو غير مخول');
    tx.update(ref,{status:'arrived',arrivedAt:Date.now(),version:nextVersion(b),updatedAt:FieldValue.serverTimestamp()});
    tx.delete(codeRef);
    tx.create(db.collection('booking_action_audit').doc(),{bookingId:ref.id,actorUid:u.uid,action:'qrCheckIn',version:nextVersion(b),before:{status:'confirmed'},after:{status:'arrived'},createdAt:FieldValue.serverTimestamp()});
  }); return {ok:true,bookingId:ref.id};
});
exports.saveBookingVenue = onCall(async r => {
  const u = await actor(r), d = r.data;
  if (u.isAdmin !== true && d.ownerId !== u.uid) throw new HttpsError('permission-denied', 'للمالك أو الإدارة فقط');
  const ownerId = id(d.ownerId), owner = (await db.doc(`users/${ownerId}`).get()).data();
  if (!owner || owner.isBlocked) fail('حساب المالك غير متاح');
  const ownerDetails = person(owner);
  const cancellation = policy(()=>cancellationPolicy(d.cancellationPolicy));
  const geo={};
  if(d.latitude != null || d.longitude != null) {
    if(typeof d.latitude!=='number' || !Number.isFinite(d.latitude) || d.latitude < -90 || d.latitude > 90 || typeof d.longitude!=='number' || !Number.isFinite(d.longitude) || d.longitude < -180 || d.longitude > 180) fail('إحداثيات غير صالحة');
    Object.assign(geo,{latitude:d.latitude,longitude:d.longitude});
  }
  if (!['chalet','farm','hall','other'].includes(d.category)) fail('نوع المكان غير صالح');
  const ref = d.id ? db.doc(`booking_venues/${id(d.id)}`) : db.collection('booking_venues').doc();
  await db.runTransaction(async tx => {
    const currentActor = await actor(r,tx);
    const previous = (await tx.get(ref)).data();
    if (currentActor.isAdmin !== true && (previous ? previous.ownerId !== currentActor.uid || d.active !== previous.active : d.active !== false)) throw new HttpsError('permission-denied','لا يمكن تفعيل مكان دون الإدارة');
    if(['pending','rejected'].includes(previous?.verificationStatus) && d.active===true) fail('وثّق الملكية قبل التفعيل');
    const commissionBps=currentActor.isAdmin===true && d.commissionBps!=null ? d.commissionBps : previous?.commissionBps || 0;
    if(!Number.isInteger(commissionBps) || commissionBps<0 || commissionBps>10000) fail('عمولة غير صالحة');
    const currentOwner = (await tx.get(db.doc(`users/${ownerId}`))).data();
    if (!currentOwner || currentOwner.isBlocked) fail('حساب المالك غير متاح');
    if (previous && previous.ownerId !== ownerId) fail('استخدم طلب نقل الملكية المعتمد');

    // Admin-controlled dynamic deposit resolution (no hardcoded 50000 override on owner venues).
    const requestedDeposit = (currentActor.isAdmin === true && (d.deposit ?? d.pricing?.deposit) != null)
      ? (d.deposit ?? d.pricing?.deposit)
      : undefined;
    const categoryDeposit = await resolveCategoryDeposit(tx, d.category);
    let effectiveDeposit;
    let depositOverride = previous?.depositOverride === true;
    let depositSource = previous?.depositSource || 'category';

    if (currentActor.isAdmin === true && requestedDeposit !== undefined) {
      effectiveDeposit = policy(() => venueDeposit({ ...d, deposit: requestedDeposit }));
      depositOverride = true;
      depositSource = 'venue_override';
    } else if (previous?.depositOverride === true && Number.isSafeInteger(previous.deposit) && previous.deposit > 0) {
      effectiveDeposit = previous.deposit;
      depositOverride = true;
      depositSource = 'venue_override';
    } else if (categoryDeposit !== null) {
      effectiveDeposit = categoryDeposit;
      depositOverride = false;
      depositSource = 'category';
    } else if (Number.isSafeInteger(previous?.deposit) && previous.deposit > 0) {
      effectiveDeposit = previous.deposit;
      depositOverride = false;
      depositSource = 'legacy_venue';
    } else {
      console.error('booking_missing_deposit_policy_on_save', { venueId: ref.id, category: d.category });
      fail('يجب على الإدارة ضبط قيمة العربون لهذه الفئة قبل إضافة المكان');
    }

    const pricingInput = d.pricing && typeof d.pricing === 'object' && d.pricing.version === 2
      ? { ...d, deposit: effectiveDeposit, pricing: { ...d.pricing, deposit: effectiveDeposit } }
      : { ...d, deposit: effectiveDeposit };
    const pricing = policy(() => pricingConfig(pricingInput));
    const basePrice = pricing.pricingMode==='shifts' ? pricing.shifts[0].price : pricing.pricingMode==='hourly' ? pricing.hourlyPrice : d.price;
    if (!money(basePrice, effectiveDeposit)) fail('سعر أو عربون غير صالح');
    const clearLegacyDraft = !(d.pricing && typeof d.pricing === 'object' && d.pricing.version === 2)
      ? { pricing: FieldValue.delete(), pricingDraft: FieldValue.delete() }
      : {};
    tx.set(ref, {ownerId, ownerName: ownerDetails.name, name: text(d.name,200), location: text(d.location,500), category:d.category,
      ...clearLegacyDraft, ...pricing, ...geo, ...policy(()=>discovery.metadata(d, previous)), ...(!previous && currentActor.isAdmin!==true?{verificationStatus:'pending'}:{}), commissionBps, cancellationPolicy:cancellation, price:basePrice, deposit:effectiveDeposit, depositOverride, depositSource, terms:text(d.terms,5000), active:d.active === true, updatedAt:FieldValue.serverTimestamp()}, {merge:true});
    tx.create(db.collection('booking_venue_audit').doc(),{venueId:ref.id,actorUid:u.uid,before:previous || null,after:{...pricing,cancellationPolicy:cancellation,price:basePrice,deposit:effectiveDeposit,depositOverride,depositSource,terms:d.terms,active:d.active === true},createdAt:FieldValue.serverTimestamp()});
  });
  return {id:ref.id};
});
exports.requestBooking = onCall(async r => {
  const u = await actor(r), d = r.data, customer = person(u);
  const guest = policy(() => validateGuestInput(d, customer));
  const ref = db.doc(`bookings/${u.uid}_${id(d.requestId)}`), venueRef = db.doc(`booking_venues/${id(d.venueId)}`);
  const start = Number(d.start), end = Number(d.end);
  if (!Number.isSafeInteger(start) || !Number.isSafeInteger(end) || start <= Date.now() || end <= start || end-start > 31*86400000) fail('موعد غير صالح');
  await db.runTransaction(async tx => {
    const platformDoc = await tx.get(db.doc('booking_settings/platform_controls'));
    if (platformDoc.exists) {
      const pData = platformDoc.data();
      if (pData && pData.isBookingsEnabled === false) {
        throw new HttpsError('failed-precondition', pData.maintenanceMessage || 'خدمة الحجوزات متوقفة مؤقتاً لأعمال الصيانة والتحديث');
      }
    }
    const u=await actor(r,tx),customer=person(u);
    const validatedGuest = policy(() => validateGuestInput(d, customer));
    const existing = await tx.get(ref); if (existing.exists) return;
    const venue = (await tx.get(venueRef)).data();
    if (!venue?.cancellationPolicy) fail('يجب على الإدارة تهيئة سياسة الإلغاء للمكان');
    const categoryDeposit = await resolveCategoryDeposit(tx, venue.category);
    const explicitVenueDeposit = policy(() => venueDeposit(venue));
    const expectedDeposit = venue.depositOverride === true && explicitVenueDeposit !== null
      ? explicitVenueDeposit
      : (categoryDeposit ?? explicitVenueDeposit);
    if (!expectedDeposit) {
      console.error('booking_missing_deposit_policy_on_request', { venueId: venueRef.id, category: venue.category });
      fail('يجب على الإدارة ضبط قيمة العربون لهذه الفئة قبل قبول الحجوزات');
    }
    if (!venue?.active) fail('هذا المكان غير متاح للحجز حالياً');
    if (venue.ownerId === u.uid) fail('لا يمكنك حجز مكانك الخاص');
    if (String(d.acceptedTerms ?? '').trim() !== String(venue.terms ?? '').trim() || d.deposit !== expectedDeposit) fail('راجع الأسعار والشروط الحالية');
    const pricedVenue = venue.pricing && typeof venue.pricing === 'object' && venue.pricing.version === 2
      ? { ...venue, deposit: expectedDeposit, pricing: { ...venue.pricing, deposit: expectedDeposit } }
      : { ...venue, deposit: expectedDeposit };
    const priced = policy(() => quote(pricedVenue, { ...d, start, end }));
    if (d.price !== priced.total || d.cancellationPolicy?.freeCancellationHours !== venue.cancellationPolicy?.freeCancellationHours || d.cancellationPolicy?.lateRefundPercent !== venue.cancellationPolicy?.lateRefundPercent) fail('راجع السعر وسياسة الإلغاء');
    const owner = (await tx.get(db.doc(`users/${venue.ownerId}`))).data();
    if (!owner || owner.isBlocked) fail('المالك غير متاح');
    const ownerDetails = person(owner);
    const occupied = await tx.get(db.collection('bookings').where('venueId','==',venueRef.id));
    const closures = await tx.get(db.collection('booking_closures').where('venueId','==',venueRef.id));
    if (closures.docs.some(s=>s.data().active && overlaps({start,end},s.data()))) fail('الموعد غير متاح');
    if (occupied.docs.some(s => blocks(s.data(),Date.now()) && overlaps({start,end},s.data()))) fail('الموعد محجوز');
    const shiftIdValue = priced.pricing?.id || priced.pricing?.kind || (typeof d.shiftId === 'string' ? d.shiftId : null);
    tx.create(ref, {venueId:venueRef.id, venueName:venue.name, category:venue.category, location:venue.location,
      ownerId:venue.ownerId, ownerName:ownerDetails.name,
      customerId:u.uid, customerName:validatedGuest.customerName, customerPhone:validatedGuest.customerPhone, guestCount:validatedGuest.guestCount,
      start,end,total:priced.total,pricing:priced.pricing,...(shiftIdValue ? { shiftId: shiftIdValue } : {}),commissionBps:venue.commissionBps || 0,commissionBasis:'deposit',cancellationPolicy:venue.cancellationPolicy || null,deposit:expectedDeposit,paid:0,remaining:priced.total,terms:venue.terms,
      notes:typeof d.notes === 'string' ? d.notes.slice(0,1000) : '', status:'requested', version:0,
      createdAt:FieldValue.serverTimestamp(),updatedAt:FieldValue.serverTimestamp()});
    tx.create(db.collection('booking_action_audit').doc(),{bookingId:ref.id,actorUid:u.uid,action:'request',version:0,before:null,after:{status:'requested',total:priced.total,deposit:expectedDeposit},createdAt:FieldValue.serverTimestamp()});
    tx.update(venueRef,{bookingRevision:FieldValue.increment(1)});
  }); return {id:ref.id};
});
exports.actOnBooking = onCall({memory:'512MiB',timeoutSeconds:120},async r => {
  const u = await actor(r), d = r.data, ref = db.doc(`bookings/${id(d.bookingId)}`);
  let receipt;
  if (d.action === 'submitPayment') {
    const path = text(d.receiptPath,512);
    if (!path.startsWith(`booking_receipts/${ref.id}/${u.uid}/`) || !/\/[0-9]+\.jpg$/.test(path)) fail('إيصال غير صالح');
    const file=bookingStorageBucket().file(path), [meta] = await file.getMetadata();
    if (!await validReceiptFile(file,meta)) fail('إيصال غير صالح أو رفع غير مكتمل');
    receipt = path;
  }
  await db.runTransaction(async tx => {
    const u = await actor(r, tx); // Revocation/blocking conflicts with the financial transaction.
    const b = (await tx.get(ref)).data(); if (!b) fail('الحجز غير موجود');
    const venueRef = db.doc(`booking_venues/${b.venueId}`);
    const venue = (await tx.get(venueRef)).data(); // Serializes inventory mutations.
    const staff=(await tx.get(db.doc(`booking_venue_staff/${b.venueId}_${u.uid}`))).data();
    const currentOwner=venue?(await tx.get(db.doc(`users/${venue.ownerId}`))).data():null;
    const ownerActive=!!currentOwner && !currentOwner.isBlocked;
    const staffActive=staff?.ownerId===venue?.ownerId && staff?.scopes?.length>0;
    const operates=ownerActive && (u.uid===b.ownerId || (staffActive && staff.scopes.includes('bookings')) || (u.isAdmin===true && u.uid!==b.customerId));
    const checksIn=ownerActive && (u.uid===b.ownerId || (staffActive && staff.scopes.includes('checkin')) || (u.isAdmin===true && u.uid!==b.customerId));
    const config = (await tx.get(db.doc('settings/bookings'))).data() || {};
    const paymentConfig = d.action === 'submitPayment' ? (await tx.get(db.doc(CONFIG))).data() : null;
    const now = Date.now(), patch = {};
    // Retrying a completed operation is safe only for its original actor/payload.
    if (d.action === 'submitPayment' && b.customerId === u.uid && b.receiptPath === receipt && b.paymentMethod === d.method && b.transactionNumber === d.transactionNumber && b.paymentAccount === d.expectedNumber) return;
    if (d.action === 'approve') {
      const platformDoc = await tx.get(db.doc('booking_settings/platform_controls'));
      if (platformDoc.exists) {
        const pData = platformDoc.data();
        if (pData && pData.isBookingsEnabled === false) {
          throw new HttpsError('failed-precondition', pData.maintenanceMessage || 'خدمة الحجوزات متوقفة مؤقتاً لأعمال الصيانة والتحديث');
        }
      }
      if (!operates || b.status !== 'requested' || b.start <= now || !venue?.active) fail('لا يمكن قبول الحجز');
      const occupied = await tx.get(db.collection('bookings').where('venueId','==',b.venueId));
      const closures = await tx.get(db.collection('booking_closures').where('venueId','==',b.venueId));
      if (closures.docs.some(s=>s.data().active && overlaps(b,s.data()))) fail('الموعد غير متاح');
      if (occupied.docs.some(s=>s.id!==ref.id && blocks(s.data(),now) && overlaps(b,s.data()))) fail('الموعد محجوز');
      const minutes = Number.isInteger(config.holdMinutes) && config.holdMinutes>=5 && config.holdMinutes<=10080 ? config.holdMinutes : 120;
      Object.assign(patch,{status:'held',holdUntil:Math.min(now+minutes*60000,b.start)});
    } else if (d.action === 'reject') {
      if (!operates || b.status !== 'requested') fail('لا يمكن الرفض');
      Object.assign(patch,{status:'rejected',reason:text(d.reason)});
    } else if (d.action === 'submitPayment') {
      if (u.uid !== b.customerId || b.status !== 'held' || b.holdUntil<=now || !['qicard','zaincash'].includes(d.method)) fail('انتهت المهلة أو طريقة الدفع غير صالحة');
      const snapshot = recipient(paymentConfig, d.method, d.expectedNumber);
      const transfer = text(d.transactionNumber,200).normalize('NFKC').trim().toLowerCase();
      const transferRef = db.doc(`booking_payment_references/${createHash('sha256').update(`${d.method}:${snapshot.number}:${transfer}`).digest('hex')}`);
      if ((await tx.get(transferRef)).exists) fail('مرجع التحويل مستخدم؛ راجع الإدارة');
      tx.create(transferRef,{bookingId:ref.id,customerId:u.uid,createdAt:FieldValue.serverTimestamp()});
      Object.assign(patch,{status:'payment_review',receiptPath:receipt,paymentMethod:d.method,transactionNumber:text(d.transactionNumber,200),paymentAccount:snapshot.number,paymentAccountSnapshot:snapshot,submittedAt:FieldValue.serverTimestamp()});
    } else if (d.action === 'confirmPayment' || d.action === 'rejectPayment') {
      requireBookingFinanceAuthority(u, b, staffActive);
      if (!['payment_review','cancel_requested'].includes(b.status)) {
        const alreadyReviewed = ['confirmed','payment_rejected','cancelled','arrived','completed'].includes(b.status) && !!b.reviewedBy;
        throw new HttpsError('failed-precondition',
          alreadyReviewed ? 'تمت مراجعة عربون هذا الحجز مسبقاً؛ حدّث الصفحة لعرض حالته الحالية.' : 'الحجز ليس بانتظار مراجعة العربون حالياً؛ يجب أن يرفع الزبون إيصال الدفع أولاً.',
          {reason: alreadyReviewed ? 'already_reviewed' : 'not_awaiting_payment_review', status: String(b.status || '')});
      }
      if (d.action==='confirmPayment' && !money(b.total,b.deposit)) fail('الحجز القديم يحتاج مبالغ معتمدة قبل اعتماد العربون');
      const confirmedOwnerPhone = d.action==='confirmPayment' && b.status==='payment_review' ? (currentOwner?.phone || currentOwner?.phoneNumber || b.ownerPhone || null) : null;
      Object.assign(patch,d.action==='confirmPayment' ? {status:'confirmed',paid:b.deposit,remaining:b.total-b.deposit,...(confirmedOwnerPhone ? {ownerPhone:confirmedOwnerPhone} : {})} : {status:'payment_rejected',reason:text(d.reason)});
      if (b.status === 'cancel_requested') {
        const refundDue = d.action==='confirmPayment' ? policy(()=>refund({...b,paid:b.deposit},b.cancelledAt,b.cancellationByVenue)) : 0;
        Object.assign(patch,{status:'cancelled',remaining:0,contractRemaining:b.total-b.deposit,refundDue,refundStatus:refundDue>0?'pending':'none',refunded:0});
      }
      patch.reviewedBy = u.uid;
    } else if (d.action === 'cancel') {
      if (!['requested','held','confirmed','payment_review'].includes(b.status) || (u.uid!==b.customerId && u.uid!==b.ownerId && u.isAdmin !== true) || b.start <= now) fail('لا يمكن إلغاء هذا الحجز');
      if (b.status === 'payment_review' && !b.cancellationPolicy) fail('الحجز القديم يحتاج سياسة تسوية معتمدة');
      const cancelledByVenue = u.uid===b.ownerId || u.isAdmin === true;
      const refundDue = b.status === 'confirmed' ? policy(()=>refund(b,now,cancelledByVenue)) : 0;
      Object.assign(patch,{status:b.status==='payment_review'?'cancel_requested':'cancelled',remaining:b.status==='payment_review'?b.remaining:0,contractRemaining:b.remaining,cancellationByVenue:cancelledByVenue,reason:text(d.reason),cancellationReason:text(d.reason),cancelledBy:u.uid,cancelledAt:now,refundDue,refundStatus:refundDue>0?'pending':'none',refunded:0});
    } else if (d.action === 'settleRefund') {
      requireBookingFinanceAuthority(u, b, staffActive);
      if (b.status !== 'cancelled' || b.refundStatus !== 'pending') fail('تسوية مالية مستقلة مطلوبة');
      const refunded=policy(()=>refundSettlement(b));
      Object.assign(patch,{refundStatus:'settled',refunded,refundReference:text(d.refundReference,200),refundSettledBy:u.uid,refundSettledAt:now});
    } else if (d.action === 'settleOwner') {
      requireBookingFinanceAuthority(u, b, staffActive);
      if (b.status!=='completed' || b.ownerSettlementStatus==='settled' || b.refundStatus==='pending') fail('تسوية مستقلة لحجز مكتمل فقط');
      const amounts=policy(()=>ownerSettlement(b));
      Object.assign(patch,{ownerSettlementStatus:'settled',...amounts,ownerSettlementReference:text(d.settlementReference,200),ownerSettledBy:u.uid,ownerSettledAt:now});
    } else if (d.action === 'arrive') {
      if (!checksIn || b.status !== 'confirmed' || now < b.start || now >= b.end) fail('لا يمكن تسجيل الوصول');
      Object.assign(patch,{status:'arrived',arrivedAt:now});
    } else if (d.action === 'complete') {
      if (!checksIn || !['confirmed','arrived'].includes(b.status) || now < b.end) fail('لم ينته الحجز');
      Object.assign(patch,{status:'completed',completedAt:now});
    } else if (d.action === 'expire') {
      if (u.isAdmin !== true || b.status!=='held' || b.holdUntil>now) fail('لم تنته المهلة');
      patch.status='expired';
    } else fail('إجراء غير صالح');
    const version = nextVersion(b);
    if(['confirmPayment','settleRefund','settleOwner'].includes(d.action)) tx.create(db.doc(`booking_ledger/${ref.id}_${version}`),{
      bookingId:ref.id,ownerId:b.ownerId,actorUid:u.uid,action:d.action,currency:'IQD',version,
      depositCollected:d.action==='confirmPayment'?b.deposit:0,refundPaid:d.action==='settleRefund'?b.refundDue:0,
      ownerPaid:patch.ownerSettled || 0,platformCommission:patch.platformCommission || 0,
      reference:d.action==='settleRefund'?patch.refundReference:d.action==='settleOwner'?patch.ownerSettlementReference:b.transactionNumber,
      createdAt:FieldValue.serverTimestamp()
    });
    tx.update(ref,{...patch,version,updatedAt:FieldValue.serverTimestamp()});
    tx.create(db.collection('booking_action_audit').doc(), {bookingId:ref.id,actorUid:u.uid,action:d.action,version,before:{status:b.status,paid:b.paid || 0,refundStatus:b.refundStatus || 'none'},after:patch,createdAt:FieldValue.serverTimestamp()});
    tx.update(venueRef,{bookingRevision:FieldValue.increment(1)});
  }); return {ok:true};
});
exports.reportBookingVenue = onCall(async r => {
  const u = await actor(r);
  const venueId = id(r.data.venueId);
  const vDoc = await db.doc(`booking_venues/${venueId}`).get();
  if (!vDoc.exists) throw new HttpsError('not-found', 'المكان غير موجود');
  const v = vDoc.data();
  const reason = text(r.data.reason, 100);
  const details = typeof r.data.details === 'string' ? r.data.details.trim().slice(0, 1000) : '';

  const openReports = await db.collection('booking_reports')
    .where('userId', '==', u.uid)
    .where('status', '==', 'open')
    .get();
  if (openReports.size >= 5) {
    throw new HttpsError('resource-exhausted', 'يرجى انتظار معالجة البلاغات المفتوحة أولاً');
  }

  const reportId = `venue_${venueId}_${u.uid}`;
  const ref = db.doc(`booking_reports/${reportId}`);
  const existing = await ref.get();
  if (existing.exists && existing.data().status === 'open') {
    throw new HttpsError('already-exists', 'لديك بلاغ مفتوح لهذا المكان بالفعل');
  }

  await ref.set({
    reportId,
    type: 'venue',
    venueId,
    venueName: v.name || 'شاليه',
    ownerId: v.ownerId,
    userId: u.uid,
    userName: displayNameOf(u),
    reason,
    details,
    status: 'open',
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp()
  });

  return { ok: true, id: reportId };
});

exports.reportBooking = onCall(async r => {
  const u = await actor(r);
  const bookingId = id(r.data.bookingId);
  const ref = db.doc(`bookings/${bookingId}`);
  const b = (await ref.get()).data();
  if (!b || ![b.customerId, b.ownerId].includes(u.uid)) throw new HttpsError('permission-denied', 'الحجز خاص بأطرافه فقط');
  const reason = text(r.data.reason, 100);
  const details = typeof r.data.details === 'string' ? r.data.details.trim().slice(0, 1000) : '';

  const openReports = await db.collection('booking_reports')
    .where('userId', '==', u.uid)
    .where('status', '==', 'open')
    .get();
  if (openReports.size >= 5) {
    throw new HttpsError('resource-exhausted', 'يرجى انتظار معالجة البلاغات المفتوحة أولاً');
  }

  const reportId = `${ref.id}_${u.uid}`;
  const reportRef = db.doc(`booking_reports/${reportId}`);
  const existing = await reportRef.get();
  if (existing.exists && existing.data().status === 'open') {
    throw new HttpsError('already-exists', 'لديك بلاغ مفتوح لهذا الحجز بالفعل');
  }

  await reportRef.set({
    reportId,
    type: 'booking',
    bookingId: ref.id,
    venueId: b.venueId || '',
    venueName: b.venueName || '',
    ownerId: b.ownerId,
    customerId: b.customerId,
    userId: u.uid,
    userName: displayNameOf(u),
    reason,
    details,
    status: 'open',
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp()
  });

  return { ok: true, id: reportId };
});

exports.reviewBookingReport = onCall(async r => {
  const reportId = id(r.data.reportId);
  const action = r.data.action; // 'dismiss', 'resolve', 'action_taken'
  if (!['dismiss', 'resolve', 'action_taken'].includes(action)) fail('إجراء غير صالح');
  const resolution = r.data.resolution ? text(r.data.resolution, 1000) : 'تمت المراجعة من قبل الإدارة';
  const ref = db.doc(`booking_reports/${reportId}`);

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    if (u.isAdmin !== true) throw new HttpsError('permission-denied', 'للإدارة فقط');
    const rSnap = await tx.get(ref);
    if (!rSnap.exists) fail('البلاغ غير موجود');
    const rep = rSnap.data();

    tx.update(ref, {
      status: action === 'dismiss' ? 'dismissed' : 'resolved',
      actionTaken: action,
      resolution,
      reviewedBy: u.uid,
      reviewedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    tx.create(db.collection('booking_venue_audit').doc(), {
      venueId: rep.venueId || 'general',
      actorUid: u.uid,
      action: 'reviewReport',
      before: { status: rep.status },
      after: { status: action === 'dismiss' ? 'dismissed' : 'resolved', actionTaken: action },
      reason: resolution,
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true, reportId };
});
exports.bookingNotifications = onDocumentWritten({document:'bookings/{bookingId}',retry:true}, async event => {
  const b=event.data.after.data(), before=event.data.before.data();
  if (!b || before?.status===b.status && before?.refundStatus===b.refundStatus) return;
  const admins=await db.collection('users').where('isAdmin','==',true).get();
  const reviewers=await db.collection('users').where('canReviewBookingPayments','==',true).get();
  const adminIds = admins.docs.filter(s=>!s.data().isBlocked).map(s=>s.id);
  const reviewerIds = reviewers.docs.filter(s=>!s.data().isBlocked).map(s=>s.id);
  const recipients = resolveBookingRecipients(b, { reviewers: reviewerIds, admins: adminIds });
  for (const userId of recipients) {
    const recipientUser=(await db.doc(`users/${userId}`).get()).data();
    if(!recipientUser || recipientUser.isBlocked) continue;
    const ref=db.doc(`notifications/booking_${event.params.bookingId}_${b.version}_${userId}`);
    try { await ref.create({notificationId:ref.id,type:'booking',bookingId:event.params.bookingId,target:'user',userId,
      title:'تحديث الحجز',message:`${b.customerName} — ${b.venueName}: ${b.refundStatus==='settled' ? 'تمت تسوية الاسترداد' : ({requested:'طلب جديد',held:'حجز مؤقت',cancel_requested:'إلغاء بانتظار مراجعة الإيصال',payment_review:'مراجعة العربون',confirmed:'حجز مؤكد',rejected:'طلب مرفوض',cancelled:'حجز ملغي',expired:'انتهت مهلة الدفع',payment_rejected:'إيصال مرفوض',arrived:'تم تسجيل الوصول',completed:'اكتملت الزيارة'}[b.status] || b.status)}`,deliveryType:'external',readBy:[],createdAt:FieldValue.serverTimestamp()}); }
    catch(e) { if(e.code!==6) throw e; }
  }
});
exports.expireBookingHolds = onSchedule('every 5 minutes', async () => {
  const due=await db.collection('bookings').where('status','==','held').where('holdUntil','<=',Date.now()).limit(200).get();
  for (const s of due.docs) await db.runTransaction(async tx=> {
    const b=(await tx.get(s.ref)).data();
    if(b.status==='held' && b.holdUntil<=Date.now()) {
      tx.update(s.ref,{status:'expired',version:nextVersion(b),updatedAt:FieldValue.serverTimestamp()});
      tx.create(db.collection('booking_action_audit').doc(),{bookingId:s.id,actorUid:'system',action:'expire',version:nextVersion(b),before:{status:b.status},after:{status:'expired'},createdAt:FieldValue.serverTimestamp()});
    }
  });
});

// Public projection deliberately excludes customer/booking identifiers.
exports.getPublishedBookingReviews = onCall(async r => {
  await actor(r);
  const venueId = id(r.data.venueId);
  const venue = (await db.doc(`booking_venues/${venueId}`).get()).data();
  if (!venue?.active) fail('المكان غير متاح');
  const records = await db.collection('booking_reviews').where('venueId', '==', venueId).get();
  const approved = records.docs.filter(d => d.data().status === 'approved');
  approved.sort((a,b) => (b.data().createdAt?.toMillis() || 0) - (a.data().createdAt?.toMillis() || 0));
  return {count:approved.length, average:approved.length ? approved.reduce((sum,d)=>sum+d.data().rating,0)/approved.length : 0,
    reviews:approved.slice(0,50).map(d=>({rating:d.data().rating,comment:d.data().comment,verified:true}))};
});
exports.moderateBookingReview = onCall(async r => {
  const ref = db.doc(`booking_reviews/${id(r.data.reviewId)}`);
  if (typeof r.data.approved !== 'boolean') fail('قرار غير صالح');
  await db.runTransaction(async tx => {
    const u=await actor(r,tx), review=(await tx.get(ref)).data();
    if (!review || !u.isAdmin) fail('للإدارة فقط');
    const b=(await tx.get(db.doc(`bookings/${review.bookingId}`))).data();
    const v=(await tx.get(db.doc(`booking_venues/${review.venueId}`))).data();
    if (!b || b.status!=='completed' || b.customerId!==review.customerId || [b.customerId,b.ownerId,v?.ownerId].includes(u.uid)) fail('مراجعة مستقلة لحجز مكتمل مطلوبة');
    const status=r.data.approved?'approved':'rejected';
    tx.update(ref,{status,reviewedBy:u.uid,reviewedAt:FieldValue.serverTimestamp()});
    tx.create(db.collection('booking_venue_audit').doc(),{venueId:review.venueId,actorUid:u.uid,action:'moderateReview',after:{reviewId:ref.id,status},createdAt:FieldValue.serverTimestamp()});
  }); return {ok:true};
});
exports.openBookingSupportTicket = onCall(async r => {
  const bookingId = id(r.data.bookingId);
  const requestId = id(r.data.requestId);
  const ref = db.doc(`booking_support/${id(r.auth?.uid)}_${requestId}`);
  const subject = text(r.data.subject, 200);
  const message = text(r.data.message, 2000);
  const disputeType = typeof r.data.disputeType === 'string' && r.data.disputeType.trim()
    ? r.data.disputeType.trim().slice(0, 50)
    : (typeof r.data.type === 'string' && r.data.type.trim() ? r.data.type.trim().slice(0, 50) : 'general');

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    const b = (await tx.get(db.doc(`bookings/${bookingId}`))).data();
    if (!b || ![b.customerId, b.ownerId].includes(u.uid)) fail('الدعم لأطراف الحجز فقط');
    const existing = await tx.get(ref);
    if (existing.exists) return;
    const open = await tx.get(db.collection('booking_support').where('userId', '==', u.uid));
    if (open.docs.filter(d => !['resolved', 'closed'].includes(d.data().status)).length >= 5) {
      fail('تابع التذاكر المفتوحة أولًا');
    }

    const role = u.uid === b.customerId ? 'customer' : 'owner';
    const otherPartyId = u.uid === b.customerId ? b.ownerId : b.customerId;
    const initialMsg = {
      senderUid: u.uid,
      senderName: displayNameOf(u, u.isAdmin === true ? 'الإدارة' : 'مستخدم'),
      senderRole: role,
      text: message,
      createdAt: Date.now()
    };

    tx.create(ref, {
      ticketId: ref.id,
      bookingId,
      venueId: b.venueId || '',
      venueName: b.venueName || '',
      customerId: b.customerId,
      ownerId: b.ownerId,
      userId: u.uid,
      userName: displayNameOf(u),
      openedByRole: role,
      otherPartyId,
      type: disputeType,
      subject,
      message,
      messages: [initialMsg],
      status: 'open',
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp()
    });
  });
  return { id: ref.id };
});

exports.addBookingSupportMessage = onCall(async r => {
  const ticketId = id(r.data.ticketId);
  const ref = db.doc(`booking_support/${ticketId}`);
  const msgText = text(r.data.message, 2000);

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    const t = (await tx.get(ref)).data();
    if (!t) fail('التذكرة غير موجودة');
    if (['resolved', 'closed'].includes(t.status)) fail('التذكرة مغلقة ولا تقبل ردوداً إضافية');
    const currentCount = Array.isArray(t.messages) ? t.messages.length : 0;
    if (currentCount >= 50) fail('تم الوصول للحد الأقصى لرسائل التذكرة (50 رسالة)');

    const isCustomer = u.uid === t.customerId;
    const isOwner = u.uid === t.ownerId;
    const isCreator = u.uid === t.userId;
    const isAdmin = u.isAdmin === true;
    if (!isCustomer && !isOwner && !isCreator && !isAdmin) fail('غير مصرح لك بالرد على هذه التذكرة');

    const role = isAdmin ? 'admin' : (isCustomer ? 'customer' : (isOwner ? 'owner' : 'user'));
    const newMsg = {
      senderUid: u.uid,
      senderName: displayNameOf(u, u.isAdmin === true ? 'الإدارة' : 'مستخدم'),
      senderRole: role,
      text: msgText,
      createdAt: Date.now()
    };

    const patch = {
      messages: FieldValue.arrayUnion(newMsg),
      updatedAt: FieldValue.serverTimestamp()
    };

    if (role === 'customer' && t.status === 'awaiting_customer') {
      patch.status = 'under_review';
    } else if (role === 'owner' && t.status === 'awaiting_owner') {
      patch.status = 'under_review';
    }

    tx.update(ref, patch);

    const targetUids = new Set();
    if (isAdmin) {
      if (t.customerId) targetUids.add(t.customerId);
      if (t.ownerId) targetUids.add(t.ownerId);
      if (t.userId) targetUids.add(t.userId);
    } else {
      if (t.otherPartyId) targetUids.add(t.otherPartyId);
    }
    targetUids.delete(u.uid);

    for (const targetUid of targetUids) {
      const note = db.collection('notifications').doc();
      tx.create(note, {
        notificationId: note.id,
        type: 'booking',
        bookingId: t.bookingId,
        target: 'user',
        userId: targetUid,
        title: 'رد جديد على تذكرة الحجز',
        message: `${displayNameOf(u, isAdmin ? 'الإدارة' : 'مستخدم')}: ${msgText.slice(0, 60)}`,
        deliveryType: 'external',
        readBy: [],
        createdAt: FieldValue.serverTimestamp()
      });
    }
  });
  return { ok: true };
});

exports.attachBookingDisputeEvidence = onCall(async r => {
  const ticketId = id(r.data.ticketId);
  const ref = db.doc(`booking_support/${ticketId}`);
  const fileUrl = r.data.fileUrl ? text(r.data.fileUrl, 1000) : '';
  const fileName = text(r.data.fileName, 255);
  const fileType = text(r.data.fileType, 100);
  const fileSize = typeof r.data.fileSize === 'number' ? r.data.fileSize : 0;
  const storagePath = r.data.storagePath ? text(r.data.storagePath, 500) : '';
  const note = r.data.note ? text(r.data.note, 500) : '';

  if (!storagePath && !fileUrl) {
    fail('مسار أو رابط الدليل مطلوب');
  }
  if (storagePath && (!storagePath.startsWith(`booking_dispute_evidence/${ticketId}/`) || storagePath.includes('..') || !/^booking_dispute_evidence\/[A-Za-z0-9_-]+\/[A-Za-z0-9_-]+\/[A-Za-z0-9._-]+\.(jpg|jpeg|png|webp|pdf)$/i.test(storagePath))) {
    fail('مسار الدليل غير صالح');
  }

  // Validate allowed mime types
  const allowedMimeTypes = ['image/jpeg', 'image/png', 'image/webp', 'application/pdf'];
  if (!allowedMimeTypes.includes(fileType)) {
    fail('نوع الملف غير مدعوم، المسموح به صور (JPEG/PNG/WEBP) أو مستندات PDF فقط');
  }

  // Validate size <= 10MB
  if (fileSize <= 0 || fileSize > 10 * 1024 * 1024) {
    fail('حجم الملف يجب ألا يتجاوز 10 ميغابايت');
  }

  // Sanitize filename
  if (!/^[a-zA-Z0-9_\-\.\s\(\)]+$/.test(fileName)) {
    fail('اسم الملف يحتوي على رموز غير صالحة');
  }

  let evidenceId;
  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    const t = (await tx.get(ref)).data();
    if (!t) fail('التذكرة غير موجودة');
    if (['resolved', 'closed'].includes(t.status)) {
      fail('لا يمكن إضافة أدلة لتذكرة نزاع مغلقة أو تم حلها');
    }

    const isCustomer = u.uid === t.customerId;
    const isOwner = u.uid === t.ownerId;
    const isCreator = u.uid === t.userId;
    const isAdmin = u.isAdmin === true;
    if (!isCustomer && !isOwner && !isCreator && !isAdmin) {
      fail('غير مصرح لك بإرفاق أدلة في هذا النزاع');
    }

    const currentEvidence = Array.isArray(t.evidence) ? t.evidence : [];
    if (currentEvidence.length >= 20) {
      fail('تم الوصول للحد الأقصى لعدد الأدلة المرفقة (20 دليلاً)');
    }

    evidenceId = `ev_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
    const role = isAdmin ? 'admin' : (isCustomer ? 'customer' : (isOwner ? 'owner' : 'user'));

    const evidenceEntry = {
      id: evidenceId,
      fileName,
      fileUrl,
      storagePath,
      fileType,
      fileSize,
      note,
      uploadedByUid: u.uid,
      uploadedByName: displayNameOf(u, isAdmin ? 'الإدارة' : 'مستخدم'),
      uploadedByRole: role,
      uploadedAt: Date.now()
    };

    tx.update(ref, {
      evidence: FieldValue.arrayUnion(evidenceEntry),
      updatedAt: FieldValue.serverTimestamp()
    });

    // Audit log
    tx.create(db.collection('booking_action_audit').doc(), {
      bookingId: t.bookingId || '',
      ticketId: ref.id,
      action: 'disputeEvidenceAttached',
      actorUid: u.uid,
      after: {
        ticketId,
        evidenceId,
        fileName,
        fileType,
        fileSize,
        uploadedByRole: role
      },
      createdAt: FieldValue.serverTimestamp()
    });
  });

  return { ok: true, evidenceId };
});

exports.updateBookingSupportTicket = onCall(async r => {
  const ref = db.doc(`booking_support/${id(r.data.ticketId)}`);
  const response = r.data.response ? text(r.data.response, 2000) : '';
  const resolution = r.data.resolution ? text(r.data.resolution, 2000) : response;
  const validStatuses = ['in_progress', 'under_review', 'awaiting_customer', 'awaiting_owner', 'resolved', 'closed'];
  if (!validStatuses.includes(r.data.status)) fail('حالة غير صالحة');

  await db.runTransaction(async tx => {
    const u = await actor(r, tx);
    const t = (await tx.get(ref)).data();
    if (!t || !u.isAdmin || [t.userId, t.customerId, t.ownerId].includes(u.uid)) fail('للإدارة المستقلة فقط');

    const patch = {
      status: r.data.status,
      assignedTo: u.uid,
      updatedAt: FieldValue.serverTimestamp()
    };

    if (response) {
      patch.response = response;
      patch.messages = FieldValue.arrayUnion({
        senderUid: u.uid,
        senderName: displayNameOf(u, u.isAdmin === true ? 'الإدارة' : 'مستخدم'),
        senderRole: 'admin',
        text: response,
        createdAt: Date.now()
      });
    }

    if (['resolved', 'closed'].includes(r.data.status)) {
      patch.resolution = resolution || response || 'تم إنهاء المتابعة';
      patch.resolvedBy = u.uid;
      patch.resolvedAt = FieldValue.serverTimestamp();

      tx.create(db.collection('booking_action_audit').doc(), {
        bookingId: t.bookingId,
        ticketId: ref.id,
        action: 'resolveSupportTicket',
        actorUid: u.uid,
        decision: r.data.status,
        resolution: resolution || response || 'تم إنهاء المتابعة',
        createdAt: FieldValue.serverTimestamp()
      });
    }

    tx.update(ref, patch);

    const recipients = new Set([t.userId, t.customerId, t.ownerId].filter(Boolean));
    recipients.delete(u.uid);
    for (const targetUid of recipients) {
      const note = db.collection('notifications').doc();
      tx.create(note, {
        notificationId: note.id,
        type: 'booking',
        bookingId: t.bookingId,
        target: 'user',
        userId: targetUid,
        title: 'تحديث تذكرة/نزاع الحجز',
        message: ['resolved', 'closed'].includes(r.data.status)
          ? `قرار الإدارة: ${resolution || response || 'تم حل التذكرة'}`
          : `تم تحديث حالة التذكرة إلى: ${r.data.status}`,
        deliveryType: 'external',
        readBy: [],
        createdAt: FieldValue.serverTimestamp()
      });
    }
  });
  return { ok: true };
});

// Batched discovery checks expose only IDs and availability, never guest details.
exports.findAvailableBookingVenues = onCall(async r=>{
  await actor(r);
  const range=interval(r.data), ids=r.data.venueIds;
  if(!Array.isArray(ids) || ids.length>50 || new Set(ids).size!==ids.length) fail('اختر حتى 50 مكانًا');
  const available=[];
  for(const venueId of ids.map(id)) {
    const v=(await db.doc(`booking_venues/${venueId}`).get()).data();
    if(!v?.active) continue;
    const owner=(await db.doc(`users/${v.ownerId}`).get()).data();
    if(!owner || owner.isBlocked) continue;
    const [bookings,closures]=await Promise.all([db.collection('bookings').where('venueId','==',venueId).get(),db.collection('booking_closures').where('venueId','==',venueId).get()]);
    if(!bookings.docs.some(d=>blocks(d.data(),Date.now()) && overlaps(range,d.data())) && !closures.docs.some(d=>d.data().active && overlaps(range,d.data()))) available.push(venueId);
  }
  return {venueIds:available,checkedAt:Date.now()};
});
exports.remindBookingCustomers = onSchedule('every 15 minutes',async()=>{
  const now=Date.now();
  for(const status of ['confirmed','held']) {
    const field=status==='held'?'holdUntil':'start';
    const docs=await db.collection('bookings').where('status','==',status).where(field,'>',now).where(field,'<=',now+(status==='held'?30*60000:24*3600000)).get();
    for(const doc of docs.docs) await db.runTransaction(async tx=>{
      const b=(await tx.get(doc.ref)).data();
      if(!b || b.status!==status || b[field]<=Date.now()) return;
      const user=(await tx.get(db.doc(`users/${b.customerId}`))).data();
      const note=db.doc(`notifications/booking_reminder_${doc.id}_${status}_${b[field]}`);
      const previous=await tx.get(note);
      if(!user || user.isBlocked || previous.exists) return;
      tx.create(note,{notificationId:note.id,type:'booking',bookingId:doc.id,target:'user',userId:b.customerId,title:'تذكير بالحجز',message:status==='held'?'اقترب انتهاء مهلة إرسال العربون؛ راجع الحجز':'موعد دخولك خلال 24 ساعة؛ راجع تفاصيل الحجز',deliveryType:'external',readBy:[],createdAt:FieldValue.serverTimestamp()});
    });
  }
});

exports.removeBookingMedia = onCall(async r=>{
  const venueId=id(r.data.venueId), path=text(r.data.path,512), filename=path.split('/').pop();
  if(!path.startsWith(`booking_media/${venueId}/`) || !/^booking_media\/[^/]+\/[^/]+\/[A-Za-z0-9_-]+\.(jpg|png|mp4)$/.test(path)) fail('ملف غير صالح');
  const venueRef=db.doc(`booking_venues/${venueId}`), mediaRef=db.doc(`booking_media_reviews/${venueId}_${filename}`);
  await db.runTransaction(async tx=>{
    const u=await actor(r,tx), venue=(await tx.get(venueRef)).data(), media=(await tx.get(mediaRef)).data();
    if(!venue || venue.ownerId!==u.uid && !u.isAdmin || !media || media.path!==path) fail('للمالك أو الإدارة فقط');
    tx.update(venueRef,{mediaPaths:FieldValue.arrayRemove(path)});
    tx.update(mediaRef,{status:'removed',removedBy:u.uid,removedAt:FieldValue.serverTimestamp()});
    tx.set(db.doc(`booking_legacy_media_deletions/${mediaRef.id}`),{mediaId:mediaRef.id,path,status:'pending',attempts:0,nextAttemptAt:0,requestedBy:u.uid,createdAt:FieldValue.serverTimestamp()});
    tx.create(db.collection('booking_venue_audit').doc(),{venueId,actorUid:u.uid,action:'removeMedia',after:{path},createdAt:FieldValue.serverTimestamp()});
  });
  // Delete the object so previously issued download URLs stop serving its bytes.
  // Durable deletion is handled by the booking cleanup queue after reference checks.
  return {ok:true,deletionQueued:true};
});

exports.deleteBookingVenue = onCall(async r => {
  const u = await actor(r), venueId = id(r.data.venueId);
  const venueRef = db.doc(`booking_venues/${venueId}`);
  await db.runTransaction(async tx => {
    const currentActor = await actor(r, tx);
    const venue = (await tx.get(venueRef)).data();
    if (!venue) fail('المكان غير موجود');
    if (currentActor.isAdmin !== true && venue.ownerId !== currentActor.uid) {
      throw new HttpsError('permission-denied', 'للمالك أو الإدارة فقط');
    }
    const bookingsSnap = await tx.get(db.collection('bookings').where('venueId', '==', venueId));
    const now = Date.now();
    const activeBookings = bookingsSnap.docs.filter(doc => {
      const b = doc.data();
      return ['requested', 'pending', 'held', 'confirmed', 'arrived', 'payment_review'].includes(b.status) ||
        (b.start && b.start > now && !['cancelled', 'rejected', 'expired'].includes(b.status));
    });
    if (activeBookings.length > 0) {
      fail('لا يمكن حذف مكان مرتبط بحجوزات نشطة أو قادمة. قم بإلغاء الحجوزات أو استكمالها أولاً');
    }
    const hasHistory = bookingsSnap.docs.length > 0;
    if (hasHistory) {
      tx.update(venueRef, {
        active: false,
        deleted: true,
        deletedAt: FieldValue.serverTimestamp(),
        deletedBy: currentActor.uid,
      });
      tx.create(db.collection('booking_venue_audit').doc(), {
        venueId,
        actorUid: currentActor.uid,
        action: 'archiveDeleteVenue',
        before: { active: venue.active },
        after: { active: false, deleted: true },
        createdAt: FieldValue.serverTimestamp(),
      });
    } else {
      tx.delete(venueRef);
      tx.create(db.collection('booking_venue_audit').doc(), {
        venueId,
        actorUid: currentActor.uid,
        action: 'hardDeleteVenue',
        before: { name: venue.name, ownerId: venue.ownerId },
        after: null,
        createdAt: FieldValue.serverTimestamp(),
      });
    }
  });
  return { ok: true };
});

exports._bookingFinanceBlock = bookingFinanceBlock;
exports._isSuperAdminUser = isSuperAdminUser;
