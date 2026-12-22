'use strict';

const crypto = require('node:crypto');
const { defineSecret } = require('firebase-functions/params');
const { HttpsError } = require('firebase-functions/v2/https');
const { FieldValue } = require('firebase-admin/firestore');

const IDENTITY_HASH_HMAC_KEY = defineSecret('IDENTITY_HASH_HMAC_KEY');

const RESTRICTED_ACCOUNT_STATUSES = new Set([
  'blocked',
  'suspended',
  'under_review',
  'pending_review',
  'disabled',
]);

function normalizeIraqiPhone(input) {
  const localizedDigits = {
    '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4',
    '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
    '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4',
    '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
  };
  let digits = String(input || '')
    .split('')
    .map((c) => localizedDigits[c] || c)
    .join('')
    .replace(/[^0-9]/g, '');

  if (digits.startsWith('00964')) digits = digits.slice(5);
  else if (digits.startsWith('964')) digits = digits.slice(3);
  else if (digits.startsWith('0')) digits = digits.slice(1);

  return /^7\d{9}$/.test(digits) ? `+964${digits}` : null;
}

function normalizeEmail(input) {
  const email = String(input || '').trim().toLowerCase();
  return email || null;
}

function sha256Hex(value) {
  return crypto.createHash('sha256').update(String(value)).digest('hex');
}

function hmacSha256Hex(value, secret) {
  return crypto
    .createHmac('sha256', String(secret))
    .update(String(value))
    .digest('hex');
}

function base64UrlId(value) {
  return Buffer.from(String(value).trim().toLowerCase(), 'utf8')
    .toString('base64url')
    .replace(/=/g, '');
}

function timingSafeHashEquals(a, b) {
  const sa = String(a || '').trim().toLowerCase();
  const sb = String(b || '').trim().toLowerCase();
  if (!sa || sa.length !== sb.length) return false;
  if (!/^[a-f0-9]+$/.test(sa) || !/^[a-f0-9]+$/.test(sb)) return false;
  const bufA = Buffer.from(sa, 'hex');
  const bufB = Buffer.from(sb, 'hex');
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

function resolveIdentityHmacSecret(explicitSecret) {
  const raw =
    explicitSecret !== undefined
      ? explicitSecret
      : process.env.IDENTITY_HASH_HMAC_KEY;
  const secret = typeof raw === 'string' ? raw.trim() : '';
  if (secret.length < 16) {
    throw new HttpsError(
      'failed-precondition',
      'المفتاح الأمني لحماية بصمة الهوية غير مهيأ',
    );
  }
  return secret;
}

function identitySecretOptions() {
  return { secrets: [IDENTITY_HASH_HMAC_KEY] };
}

function hmacDocId(normalizedValue, secret) {
  return `hmac_${hmacSha256Hex(normalizedValue, secret)}`;
}

function blockedIdentityLookupIds(normalizedValue, secret) {
  return [hmacDocId(normalizedValue, secret), sha256Hex(normalizedValue)];
}

function timestampToMs(value) {
  if (!value) return 0;
  if (typeof value.toMillis === 'function') return value.toMillis();
  if (value instanceof Date) return value.getTime();
  if (typeof value === 'number' && Number.isFinite(value)) return value;
  if (typeof value === 'object') {
    const sec = value._seconds ?? value.seconds;
    if (typeof sec === 'number' && Number.isFinite(sec)) {
      const nano = value._nanoseconds ?? value.nanoseconds ?? 0;
      return sec * 1000 + Math.floor(nano / 1000000);
    }
  }
  return 0;
}

/**
 * Pure policy evaluation for whether an account is restricted (permanently or temporarily)
 * without triggering side effects. Supports booleans, status strings, ms timestamps, and Firestore Timestamps.
 */
function evaluateAccountRestriction(userData, authRecord = null, nowMs = Date.now()) {
  const reasons = [];
  const u = userData || {};

  if (authRecord?.disabled === true) reasons.push('auth_disabled');
  if (u.disabled === true) reasons.push('user_disabled');

  const status = String(
    u.accountStatus || u.moderationStatus || u.status || '',
  )
    .trim()
    .toLowerCase();
  if (status && RESTRICTED_ACCOUNT_STATUSES.has(status)) {
    reasons.push(`status:${status}`);
  }

  const untilMs = Math.max(
    timestampToMs(u.blockedUntilMs),
    timestampToMs(u.blockedUntil),
  );
  const tempActive = untilMs > nowMs;
  if (tempActive) {
    reasons.push('temporary_block_active');
  }

  const hasPermanentFlag =
    authRecord?.disabled === true ||
    u.disabled === true ||
    (status && RESTRICTED_ACCOUNT_STATUSES.has(status)) ||
    (u.isBlocked === true && !tempActive);

  if (u.isBlocked === true && tempActive && !authRecord?.disabled && u.disabled !== true && (!status || status === 'temp_blocked' || status === 'temporary_block')) {
    reasons.push('is_blocked_with_expiry');
  } else if (u.isBlocked === true && !tempActive) {
    reasons.push('is_blocked_permanent');
  }

  const restricted = reasons.length > 0;
  if (!restricted) {
    return { restricted: false, isPermanent: false, expiresAtMs: null, reasons };
  }

  const isPermanent = Boolean(hasPermanentFlag);
  return {
    restricted: true,
    isPermanent,
    expiresAtMs: isPermanent ? null : untilMs,
    reasons,
  };
}

function isBlockedIdentitySnapActive(snap, nowMs = Date.now()) {
  if (!snap || !snap.exists) return false;
  const d = snap.data() || {};
  const expiryMs = Math.max(
    timestampToMs(d.expiresAtMs),
    timestampToMs(d.expiresAt),
  );
  if (expiryMs > 0 && expiryMs <= nowMs) {
    return false;
  }
  return true;
}

/**
 * Dual-read lookup against `blocked_identity_hashes` supporting BOTH:
 * - New HMAC-SHA256 documents (`hmac_<digest>`)
 * - Legacy unsalted SHA-256 documents (`<64-hex>`)
 * Respects `expiresAtMs`/`expiresAt` so expired temporary blocks do not permanently block users.
 */
async function findActiveBlockedIdentity({
  db,
  phones = [],
  emails = [],
  secret,
  nowMs = Date.now(),
}) {
  const refs = [];
  const descriptors = [];

  for (const rawPhone of phones) {
    const p = normalizeIraqiPhone(rawPhone);
    if (!p) continue;
    const expectedHmac = hmacSha256Hex(p, secret);
    const hmacId = `hmac_${expectedHmac}`;
    const legacyId = sha256Hex(p);
    refs.push(db.doc(`blocked_identity_hashes/${hmacId}`).get());
    descriptors.push({ kind: 'phone', scheme: 'hmac-sha256', expectedHmac });
    refs.push(db.doc(`blocked_identity_hashes/${legacyId}`).get());
    descriptors.push({ kind: 'phone', scheme: 'sha256', expectedHmac: null });
  }

  for (const rawEmail of emails) {
    const e = normalizeEmail(rawEmail);
    if (!e || e.endsWith('@login.aqar.invalid')) continue;
    const expectedHmac = hmacSha256Hex(e, secret);
    const hmacId = `hmac_${expectedHmac}`;
    const legacyId = sha256Hex(e);
    refs.push(db.doc(`blocked_identity_hashes/${hmacId}`).get());
    descriptors.push({ kind: 'email', scheme: 'hmac-sha256', expectedHmac });
    refs.push(db.doc(`blocked_identity_hashes/${legacyId}`).get());
    descriptors.push({ kind: 'email', scheme: 'sha256', expectedHmac: null });
  }

  if (!refs.length) {
    return { blocked: false, matchedKinds: [], expiredMatches: 0 };
  }

  const snaps = await Promise.all(refs);
  const matchedKinds = new Set();
  let expiredMatches = 0;

  for (let i = 0; i < snaps.length; i++) {
    const snap = snaps[i];
    const meta = descriptors[i];
    if (!snap.exists) continue;
    const data = snap.data() || {};
    if (
      meta.scheme === 'hmac-sha256' &&
      typeof data.hmacDigest === 'string' &&
      !timingSafeHashEquals(data.hmacDigest, meta.expectedHmac)
    ) {
      continue;
    }
    if (isBlockedIdentitySnapActive(snap, nowMs)) {
      matchedKinds.add(meta.kind);
    } else {
      expiredMatches++;
    }
  }

  return {
    blocked: matchedKinds.size > 0,
    matchedKinds: [...matchedKinds],
    expiredMatches,
  };
}

/**
 * Writes HMAC-SHA256 entries into `blocked_identity_hashes` when a restricted account is deleted by an Admin.
 * Preserves temporary block expiry (`expiresAtMs`) instead of silently elevating temporary blocks to permanent bans.
 * Never deletes pre-existing legacy SHA-256 entries so historical bans stay enforced during dual-read migration.
 */
async function writeBlockedIdentityHashes({
  db,
  phones = [],
  emails = [],
  sourceUid,
  actorUid,
  restriction,
  secret,
}) {
  if (!restriction?.restricted) return 0;

  const isPermanent = restriction.isPermanent === true;
  const expiresAtMs = isPermanent ? null : restriction.expiresAtMs || null;
  const reason = isPermanent
    ? 'deleted_while_restricted_permanent'
    : 'deleted_while_restricted_temporary';

  const batch = db.batch();
  let count = 0;

  const seenPhoneIds = new Set();
  for (const rawPhone of phones) {
    const p = normalizeIraqiPhone(rawPhone);
    if (!p) continue;
    const digest = hmacSha256Hex(p, secret);
    const id = `hmac_${digest}`;
    if (seenPhoneIds.has(id)) continue;
    seenPhoneIds.add(id);
    batch.set(db.doc(`blocked_identity_hashes/${id}`), {
      hashScheme: 'hmac-sha256',
      hmacDigest: digest,
      kind: 'phone',
      sourceUid,
      blockedByActorUid: actorUid,
      reason,
      isPermanent,
      expiresAtMs,
      createdAt: FieldValue.serverTimestamp(),
    });
    count++;
  }

  const seenEmailIds = new Set();
  for (const rawEmail of emails) {
    const e = normalizeEmail(rawEmail);
    if (!e || e.endsWith('@login.aqar.invalid')) continue;
    const digest = hmacSha256Hex(e, secret);
    const id = `hmac_${digest}`;
    if (seenEmailIds.has(id)) continue;
    seenEmailIds.add(id);
    batch.set(db.doc(`blocked_identity_hashes/${id}`), {
      hashScheme: 'hmac-sha256',
      hmacDigest: digest,
      kind: 'email',
      sourceUid,
      blockedByActorUid: actorUid,
      reason,
      isPermanent,
      expiresAtMs,
      createdAt: FieldValue.serverTimestamp(),
    });
    count++;
  }

  if (count > 0) {
    await batch.commit();
  }
  return count;
}

module.exports = {
  IDENTITY_HASH_HMAC_KEY,
  RESTRICTED_ACCOUNT_STATUSES,
  normalizeIraqiPhone,
  normalizeEmail,
  sha256Hex,
  hmacSha256Hex,
  base64UrlId,
  timingSafeHashEquals,
  resolveIdentityHmacSecret,
  identitySecretOptions,
  hmacDocId,
  blockedIdentityLookupIds,
  timestampToMs,
  evaluateAccountRestriction,
  isBlockedIdentitySnapActive,
  findActiveBlockedIdentity,
  writeBlockedIdentityHashes,
};
