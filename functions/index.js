const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const crypto = require("crypto");
const {
  normalizeIraqiPhone,
  normalizeEmail,
  sha256Hex,
  resolveIdentityHmacSecret,
  identitySecretOptions,
  evaluateAccountRestriction,
  findActiveBlockedIdentity,
} = require("./identity_policy");

initializeApp();
Object.assign(exports, require('./booking_functions'));
Object.assign(exports, require('./booking_external_media'));

const db = getFirestore();
Object.assign(exports, require('./chat_functions'));
Object.assign(exports, require('./analytics_presence_access'));
Object.assign(exports, require('./representative_functions'));
Object.assign(exports, require('./campaign_functions'));
Object.assign(exports, require('./account_functions'));
Object.assign(exports, require('./residential_projects_functions'));
Object.assign(exports, require('./property_publish_limits_functions'));

function phoneIndexId(phone) {
  return sha256Hex(phone);
}

function emailIndexId(email) {
  return sha256Hex(email);
}

function base64UrlId(value) {
  return Buffer.from(String(value || "").trim().toLowerCase(), "utf8")
    .toString("base64url")
    .replace(/=+$/g, "");
}

function isUsableLoginIndexData(data) {
  if (!data || typeof data !== "object") return false;
  const status = String(data.status || "").trim().toLowerCase();
  if (status === "reserved" || status === "deleted" || status === "inactive") {
    return false;
  }
  const authEmail = String(data.authEmail || "").trim().toLowerCase();
  return Boolean(authEmail && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(authEmail));
}

function legacyPhoneForms(phone) {
  const national = phone.slice(4);
  return [phone, `0${national}`, national, `964${national}`, `00964${national}`];
}

function extractClientIp(request) {
  const forwarded = String(request.rawRequest?.headers?.["x-forwarded-for"] || "")
    .split(",")[0]
    .trim();
  return String(request.rawRequest?.ip || forwarded || "unknown").trim() || "unknown";
}

async function consumeAuthAttempt(request, action, firestore = db, options = {}) {
  const ip = extractClientIp(request);
  const maxAttempts = Number.isFinite(options.maxAttempts) ? options.maxAttempts : 25;
  const now = Number.isFinite(options.nowMs) ? options.nowMs : Date.now();
  const bucketKeys = [sha256Hex(`${action}:${ip}`)];
  const identifierKey = String(options.identifierKey || "").trim();
  if (identifierKey) {
    bucketKeys.push(sha256Hex(`${action}:id:${identifierKey}`));
  }
  const refs = bucketKeys.map((key) => firestore.collection("auth_rate_limits").doc(key));
  await firestore.runTransaction(async (transaction) => {
    const snapshots = await Promise.all(refs.map((reference) => transaction.get(reference)));
    const nextCounts = snapshots.map((snapshot) => {
      const data = snapshot.data() || {};
      const windowStartedAt = Number(data.windowStartedAt || 0);
      const withinWindow = now - windowStartedAt < 15 * 60 * 1000;
      const count = withinWindow ? Number(data.count || 0) + 1 : 1;
      return { withinWindow, windowStartedAt, count };
    });
    if (nextCounts.some((entry) => entry.count > maxAttempts)) {
      throw new HttpsError("resource-exhausted", "محاولات كثيرة، حاول لاحقًا");
    }
    refs.forEach((reference, index) => {
      const entry = nextCounts[index];
      transaction.set(reference, {
        action,
        count: entry.count,
        windowStartedAt: entry.withinWindow ? entry.windowStartedAt : now,
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
  });
}

async function createPasswordAccountCore(request, options = {}) {
  const firestore = options.firestore || db;
  const authAdmin = options.authAdmin || getAuth();
  const nowMs = Number.isFinite(options.nowMs) ? options.nowMs : Date.now();

  if (!options.skipRateLimit) {
    await consumeAuthAttempt(request, "register", firestore);
  }

  // Prevent an already-restricted/blocked authenticated user (via any restriction field) from creating an alternate account
  if (request.auth?.uid) {
    const callerSnap = await firestore.doc(`users/${request.auth.uid}`).get();
    const callerData = callerSnap.data() || {};
    if (evaluateAccountRestriction(callerData, null, nowMs).restricted) {
      throw new HttpsError("permission-denied", "الحساب الحالي مقيد ولا يمكن إنشاء حساب بديل");
    }
    if (authAdmin && typeof authAdmin.getUser === "function") {
      let callerAuthRecord = null;
      try {
        callerAuthRecord = await authAdmin.getUser(request.auth.uid);
      } catch (e) {
        if (e?.code !== "auth/user-not-found") throw e;
      }
      if (evaluateAccountRestriction(callerData, callerAuthRecord, nowMs).restricted) {
        throw new HttpsError("permission-denied", "الحساب الحالي مقيد ولا يمكن إنشاء حساب بديل");
      }
    }
  }

  const name = String(request.data?.name || "").trim();
  const phone = normalizeIraqiPhone(request.data?.phone);
  const email = normalizeEmail(request.data?.email) || "";
  const password = String(request.data?.password || "");

  if (name.length < 3) throw new HttpsError("invalid-argument", "الاسم غير صحيح");
  if (!phone) throw new HttpsError("invalid-argument", "رقم الهاتف العراقي غير صحيح");
  if (password.length < 6) {
    throw new HttpsError("invalid-argument", "كلمة المرور يجب أن تتضمن 6 أحرف على الأقل");
  }
  if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    throw new HttpsError("invalid-argument", "البريد الإلكتروني غير صحيح");
  }

  // Fail closed when HMAC secret is missing or invalid; dual-read checks both HMAC-SHA256 & legacy SHA-256 and honors expiry
  const hmacSecret = resolveIdentityHmacSecret(options.hmacSecret);
  const banCheck = await findActiveBlockedIdentity({
    db: firestore,
    phones: [phone],
    emails: email ? [email] : [],
    secret: hmacSecret,
    nowMs,
  });
  if (banCheck.blocked) {
    throw new HttpsError("permission-denied", "لا يمكن إعادة التسجيل بهذه البيانات بسبب قيد حظر سابق");
  }

  if (email) {
    try {
      await authAdmin.getUserByEmail(email);
      throw new HttpsError("already-exists", "البريد الإلكتروني مستخدم مسبقًا");
    } catch (error) {
      if (error instanceof HttpsError) throw error;
      if (error.code !== "auth/user-not-found") throw error;
    }
  }
  const [legacyPhone, normalizedPhone] = await Promise.all([
    firestore.collection("users").where("phone", "in", legacyPhoneForms(phone)).limit(1).get(),
    firestore.collection("users").where("phoneNormalized", "==", phone).limit(1).get(),
  ]);
  if (!legacyPhone.empty || !normalizedPhone.empty) {
    throw new HttpsError("already-exists", "رقم الهاتف مستخدم مسبقًا");
  }

  const indexRef = firestore.collection("phone_login_index").doc(phoneIndexId(phone));
  const emailIndexRef = email
    ? firestore.collection("email_login_index").doc(emailIndexId(email))
    : null;
  const reservationId = crypto.randomUUID();
  await firestore.runTransaction(async (transaction) => {
    const existing = await transaction.get(indexRef);
    if (existing.exists) throw new HttpsError("already-exists", "رقم الهاتف مستخدم مسبقًا");
    if (emailIndexRef) {
      const existingEmail = await transaction.get(emailIndexRef);
      if (existingEmail.exists) {
        throw new HttpsError("already-exists", "البريد الإلكتروني مستخدم مسبقًا");
      }
    }
    transaction.create(indexRef, {
      phone,
      reservationId,
      status: "reserved",
      createdAt: FieldValue.serverTimestamp(),
    });
    if (emailIndexRef) {
      transaction.create(emailIndexRef, {
        email,
        reservationId,
        status: "reserved",
        createdAt: FieldValue.serverTimestamp(),
      });
    }
  });

  const authEmail = `phone-${phone.slice(1)}@login.aqar.invalid`;
  let userRecord;
  try {
    userRecord = await authAdmin.createUser({
      email: authEmail,
      password,
      displayName: name,
      disabled: false,
    });
    const userRef = firestore.collection("users").doc(userRecord.uid);
    await firestore.runTransaction(async (transaction) => {
      const reservation = await transaction.get(indexRef);
      if (!reservation.exists || reservation.data().reservationId !== reservationId) {
        throw new HttpsError("aborted", "تعذر حجز رقم الهاتف");
      }
      transaction.set(userRef, {
        uid: userRecord.uid,
        name,
        email,
        authEmail,
        phone,
        phoneNormalized: phone,
        photo: "",
        photoUrl: "",
        provider: "password",
        providers: ["password"],
        isAdmin: false,
        accountType: "user",
        officeId: "",
        activeOfficeId: "",
        accountMode: "user",
        isVerified: true,
        phoneVerified: false,
        isBlocked: false,
        createdAt: FieldValue.serverTimestamp(),
        lastLogin: FieldValue.serverTimestamp(),
      });
      transaction.set(
        indexRef,
        {
          uid: userRecord.uid,
          authEmail,
          phone,
          status: "active",
          reservationId: FieldValue.delete(),
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      if (emailIndexRef) {
        transaction.set(
          emailIndexRef,
          {
            uid: userRecord.uid,
            authEmail,
            email,
            status: "active",
            reservationId: FieldValue.delete(),
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true },
        );
      }
    });
    return { authEmail, uid: userRecord.uid };
  } catch (error) {
    if (userRecord?.uid) await authAdmin.deleteUser(userRecord.uid).catch(() => null);
    await indexRef.delete().catch(() => null);
    if (emailIndexRef) await emailIndexRef.delete().catch(() => null);
    if (error instanceof HttpsError) throw error;
    if (error.code === "auth/email-already-exists") {
      throw new HttpsError("already-exists", "رقم الهاتف أو البريد الإلكتروني مستخدم مسبقًا");
    }
    console.error("createPasswordAccount", error);
    throw new HttpsError("internal", "تعذر إنشاء الحساب");
  }
}

exports.createPasswordAccount = onCall(identitySecretOptions(), (request) =>
  createPasswordAccountCore(request),
);
exports._createPasswordAccountCore = createPasswordAccountCore;

async function isResolvedAccountRestricted(uid, firestore, authAdmin, nowMs) {
  const cleanUid = String(uid || "").trim();
  if (!cleanUid) return false;
  const userSnap = await firestore.doc(`users/${cleanUid}`).get();
  if (!userSnap.exists) return true;
  const userData = userSnap.data() || {};
  if (evaluateAccountRestriction(userData, null, nowMs).restricted) {
    return true;
  }
  if (authAdmin && typeof authAdmin.getUser === "function") {
    try {
      const authRecord = await authAdmin.getUser(cleanUid);
      if (evaluateAccountRestriction(userData, authRecord, nowMs).restricted) {
        return true;
      }
    } catch (error) {
      if (error?.code === "auth/user-not-found") return true;
      throw error;
    }
  }
  return false;
}

async function resolveEmailLoginCore(request, options = {}) {
  const firestore = options.firestore || db;
  const authAdmin = options.authAdmin || getAuth();
  const nowMs = Number.isFinite(options.nowMs) ? options.nowMs : Date.now();
  const email = normalizeEmail(request.data?.email);
  const validEmail = Boolean(email && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email));

  if (!options.skipRateLimit) {
    await consumeAuthAttempt(request, "login", firestore, {
      identifierKey: validEmail ? `email:${email}` : "",
      maxAttempts: options.maxAttempts,
      nowMs,
    });
  }
  if (!validEmail) {
    throw new HttpsError("invalid-argument", "البريد الإلكتروني غير صحيح");
  }

  const canonicalRef = firestore.collection("email_login_index").doc(emailIndexId(email));
  const legacyRef = firestore.collection("email_login_index").doc(base64UrlId(email));
  const [canonicalSnap, legacySnap] = await Promise.all([
    canonicalRef.get(),
    legacyRef.get(),
  ]);

  let resolvedUid = "";
  let resolvedAuthEmail = "";
  let needsBackfill = false;

  if (canonicalSnap.exists && isUsableLoginIndexData(canonicalSnap.data())) {
    const data = canonicalSnap.data();
    resolvedUid = String(data.uid || "").trim();
    resolvedAuthEmail = String(data.authEmail).trim().toLowerCase();
  } else if (legacySnap.exists && isUsableLoginIndexData(legacySnap.data())) {
    const data = legacySnap.data();
    resolvedUid = String(data.uid || "").trim();
    resolvedAuthEmail = String(data.authEmail).trim().toLowerCase();
    needsBackfill = true;
  } else {
    const legacyUsers = await firestore
      .collection("users")
      .where("email", "==", email)
      .limit(2)
      .get();
    if (legacyUsers.size === 1) {
      const userDoc = legacyUsers.docs[0];
      const userData = userDoc.data() || {};
      resolvedUid = userDoc.id;
      let candidate = normalizeEmail(userData.authEmail);
      if (!candidate && authAdmin && typeof authAdmin.getUser === "function") {
        try {
          const userRecord = await authAdmin.getUser(resolvedUid);
          candidate = normalizeEmail(userRecord?.email);
        } catch (error) {
          if (error?.code !== "auth/user-not-found") throw error;
        }
      }
      if (candidate) {
        resolvedAuthEmail = candidate;
        needsBackfill = true;
      }
    }
  }

  if (!resolvedAuthEmail) {
    return { authEmail: email };
  }
  if (resolvedUid && (await isResolvedAccountRestricted(resolvedUid, firestore, authAdmin, nowMs))) {
    return { authEmail: email };
  }
  if (needsBackfill) {
    await canonicalRef
      .set(
        {
          uid: resolvedUid,
          authEmail: resolvedAuthEmail,
          email,
          status: "active",
          migratedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      )
      .catch(() => null);
  }
  return { authEmail: resolvedAuthEmail };
}

async function resolvePhoneLoginCore(request, options = {}) {
  const firestore = options.firestore || db;
  const authAdmin = options.authAdmin || getAuth();
  const nowMs = Number.isFinite(options.nowMs) ? options.nowMs : Date.now();
  const phone = normalizeIraqiPhone(request.data?.phone);

  if (!options.skipRateLimit) {
    await consumeAuthAttempt(request, "login", firestore, {
      identifierKey: phone ? `phone:${phone}` : "",
      maxAttempts: options.maxAttempts,
      nowMs,
    });
  }
  if (!phone) {
    throw new HttpsError("invalid-argument", "رقم الهاتف العراقي غير صحيح");
  }

  const fallbackAuthEmail = `phone-${phone.slice(1)}@login.aqar.invalid`;
  const canonicalRef = firestore.collection("phone_login_index").doc(phoneIndexId(phone));
  const legacyRef = firestore.collection("phone_login_index").doc(base64UrlId(phone));
  const [canonicalSnap, legacySnap] = await Promise.all([
    canonicalRef.get(),
    legacyRef.get(),
  ]);

  let resolvedUid = "";
  let resolvedAuthEmail = "";
  let needsBackfill = false;
  let legacyUserRef = null;

  if (canonicalSnap.exists && isUsableLoginIndexData(canonicalSnap.data())) {
    const data = canonicalSnap.data();
    resolvedUid = String(data.uid || "").trim();
    resolvedAuthEmail = String(data.authEmail).trim().toLowerCase();
  } else if (legacySnap.exists && isUsableLoginIndexData(legacySnap.data())) {
    const data = legacySnap.data();
    resolvedUid = String(data.uid || "").trim();
    resolvedAuthEmail = String(data.authEmail).trim().toLowerCase();
    needsBackfill = true;
  } else {
    let legacyUsers = await firestore
      .collection("users")
      .where("phone", "in", legacyPhoneForms(phone))
      .limit(2)
      .get();
    if (legacyUsers.empty) {
      legacyUsers = await firestore
        .collection("users")
        .where("phoneNormalized", "==", phone)
        .limit(2)
        .get();
    }
    if (legacyUsers.size === 1) {
      const userDoc = legacyUsers.docs[0];
      const userData = userDoc.data() || {};
      resolvedUid = userDoc.id;
      legacyUserRef = userDoc.ref;
      let candidate = normalizeEmail(userData.authEmail);
      if (!candidate && authAdmin && typeof authAdmin.getUser === "function") {
        try {
          const userRecord = await authAdmin.getUser(resolvedUid);
          candidate = normalizeEmail(userRecord?.email);
        } catch (error) {
          if (error?.code !== "auth/user-not-found") throw error;
        }
      }
      if (candidate) {
        resolvedAuthEmail = candidate;
        needsBackfill = true;
      }
    }
  }

  if (!resolvedAuthEmail) {
    return { authEmail: fallbackAuthEmail };
  }
  if (resolvedUid && (await isResolvedAccountRestricted(resolvedUid, firestore, authAdmin, nowMs))) {
    return { authEmail: fallbackAuthEmail };
  }
  if (needsBackfill) {
    await canonicalRef
      .set(
        {
          uid: resolvedUid,
          authEmail: resolvedAuthEmail,
          phone,
          status: "active",
          migratedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      )
      .catch(() => null);
    if (legacyUserRef) {
      await legacyUserRef.set({ phoneNormalized: phone }, { merge: true }).catch(() => null);
    }
  }
  return { authEmail: resolvedAuthEmail };
}

exports.resolveEmailLogin = onCall((request) => resolveEmailLoginCore(request));
exports._resolveEmailLoginCore = resolveEmailLoginCore;

exports.resolvePhoneLogin = onCall((request) => resolvePhoneLoginCore(request));
exports._resolvePhoneLoginCore = resolvePhoneLoginCore;
exports._consumeAuthAttempt = consumeAuthAttempt;

// Retired legacy `sendNotificationToUser` direct FCM trigger:
// `deliverAqarPushNotification` (aqar_push_delivery.js) is the sole official
// notifications/{notificationId} push pipeline with transactional idempotency
// and bridge coordination. Removing this duplicate trigger prevents accidental
// dual push delivery if deploying all functions from main.

// Server-only office counters; source transitions are atomic and deduplicated.
const officeCounters = require('./office_counters');
exports.refreshOfficeFollowerMetrics = officeCounters.refreshOfficeFollowerMetrics;
exports.refreshOfficeReviewMetrics = officeCounters.refreshOfficeReviewMetrics;
exports.refreshOfficePropertyMetrics = officeCounters.refreshOfficePropertyMetrics;

const paymentSettings = require("./payment_accounts");
for (const name of ["getPaymentAccountSettings", "savePaymentAccountSettings", "createSubscriptionPayment", "reviewOfficeSubscription", "auditSubscriptionPayment"]) exports[name] = paymentSettings[name];

if (process.env.BOOKING_LEGACY_EXTERNAL_READS === "true") {
  Object.assign(exports, require("./booking_legacy_external_media"));
}

const gateway = require('./booking_media_gateway');
exports.bookingMediaContent = gateway.bookingMediaContent;
exports.uploadBookingVideoChunk = gateway.uploadBookingVideoChunk;

const propertyReelsSync = require('./property_reels_sync');
exports.syncPropertyReels = propertyReelsSync.syncPropertyReels;

const bookingVenueReelsSync = require('./booking_venue_reels_sync');
exports.syncBookingVenueReels = bookingVenueReelsSync.syncBookingVenueReels;

const aqarPushDelivery = require('./aqar_push_delivery');
exports.deliverAqarPushNotification = aqarPushDelivery.deliverAqarPushNotification;
