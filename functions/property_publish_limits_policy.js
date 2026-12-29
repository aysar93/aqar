'use strict';

const BAGHDAD_OFFSET_MS = 3 * 60 * 60 * 1000; // Asia/Baghdad is permanently UTC+3 (no DST)

/**
 * Returns the Iraq (Asia/Baghdad) calendar day key `YYYY-MM-DD` for any timestamp ms.
 * Always server-clock based; never trusts device time.
 */
function getBaghdadDayKey(nowMs = Date.now()) {
  const baghdadDate = new Date(nowMs + BAGHDAD_OFFSET_MS);
  const y = baghdadDate.getUTCFullYear();
  const m = String(baghdadDate.getUTCMonth() + 1).padStart(2, '0');
  const d = String(baghdadDate.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/**
 * Returns the UTC timestamp (ms) of the next 00:00:00 Asia/Baghdad midnight reset.
 */
function getNextBaghdadMidnightMs(nowMs = Date.now()) {
  const baghdadDate = new Date(nowMs + BAGHDAD_OFFSET_MS);
  const nextUtcForBaghdadMidnight = Date.UTC(
    baghdadDate.getUTCFullYear(),
    baghdadDate.getUTCMonth(),
    baghdadDate.getUTCDate() + 1,
    0,
    0,
    0,
    0,
  );
  return nextUtcForBaghdadMidnight - BAGHDAD_OFFSET_MS;
}

/**
 * Formats a limit value:
 * - `null` or `undefined`: unlimited (inherits global if user-level)
 * - integer >= 1: strict cap
 * - rejects negative, 0, non-integer, or absurdly large values (> 10000).
 */
function normalizeLimitValue(raw, { allowNull = true } = {}) {
  if (raw === null || raw === undefined || raw === '') {
    if (allowNull) return null;
    throw new Error('limit_required');
  }
  const num = Number(raw);
  if (!Number.isInteger(num) || num < 1 || num > 10000) {
    throw new Error('invalid_limit_value');
  }
  return num;
}

/**
 * Checks whether an account is strictly exempt as a verified/active real estate office
 * based solely on server-side documents (never trusts client-supplied flags).
 */
function isOfficeAccountExempt({ userData, officeData, activeOfficeId }) {
  if (!activeOfficeId || typeof activeOfficeId !== 'string' || !activeOfficeId.trim()) {
    return false;
  }
  if (!officeData || typeof officeData !== 'object') return false;
  if (officeData.status !== 'active') return false;
  const ownerId = (officeData.ownerId || '').toString().trim();
  const userId = (userData?.uid || '').toString().trim();
  if (!ownerId || (userId && ownerId !== userId)) return false;
  return true;
}

/**
 * Resolves the effective daily & active property publish limits for a user.
 * Precedence:
 * 1. Verified/active office account -> EXEMPT (unlimited)
 * 2. Active user-specific override (if not expired) -> user override (can be a number or explicit `unlimited: true`)
 * 3. Global policy (if `enabled === true`) -> global policy limits
 * 4. Otherwise -> unlimited
 */
function resolveEffectivePublishPolicy({
  isOfficeExempt = false,
  globalPolicy = null,
  userOverride = null,
  nowMs = Date.now(),
}) {
  if (isOfficeExempt) {
    return {
      source: 'office_exempt',
      isOfficeExempt: true,
      dailyLimit: null,
      activeLimit: null,
      policyEnabled: false,
    };
  }

  const hasValidOverride = (() => {
    if (!userOverride || typeof userOverride !== 'object') return false;
    if (userOverride.enabled === false) return false;
    if (userOverride.startsAtMs && nowMs < Number(userOverride.startsAtMs)) return false;
    if (userOverride.endsAtMs && nowMs > Number(userOverride.endsAtMs)) return false;
    return true;
  })();

  if (hasValidOverride) {
    const unlimited = userOverride.unlimited === true;
    return {
      source: 'user_custom',
      isOfficeExempt: false,
      dailyLimit: unlimited ? null : normalizeLimitValue(userOverride.dailyLimit, { allowNull: true }),
      activeLimit: unlimited ? null : normalizeLimitValue(userOverride.activeLimit, { allowNull: true }),
      policyEnabled: !unlimited && (userOverride.dailyLimit != null || userOverride.activeLimit != null),
    };
  }

  if (globalPolicy && globalPolicy.enabled === true) {
    return {
      source: 'global',
      isOfficeExempt: false,
      dailyLimit: normalizeLimitValue(globalPolicy.dailyLimit, { allowNull: true }),
      activeLimit: normalizeLimitValue(globalPolicy.activeLimit, { allowNull: true }),
      policyEnabled: globalPolicy.dailyLimit != null || globalPolicy.activeLimit != null,
    };
  }

  return {
    source: 'global_disabled',
    isOfficeExempt: false,
    dailyLimit: null,
    activeLimit: null,
    policyEnabled: false,
  };
}

/**
 * Evaluates whether a new property publish operation is allowed under the resolved policy.
 * Never counts edits of existing properties (`isEdit === true`).
 * Daily count is monotonic server-side so deleting & re-publishing cannot bypass the limit.
 */
function evaluatePublishAttempt({
  policy,
  dailyUsedCount = 0,
  activePropertyCount = 0,
  isEdit = false,
  isDuplicateIdempotency = false,
  nowMs = Date.now(),
}) {
  if (isEdit) {
    return { allowed: true, reason: 'edit_exempt', consumedDelta: 0 };
  }
  if (isDuplicateIdempotency) {
    return { allowed: true, reason: 'idempotent_replay', consumedDelta: 0 };
  }
  if (policy.isOfficeExempt) {
    return { allowed: true, reason: 'office_exempt', consumedDelta: 0 };
  }
  const resetAtMs = getNextBaghdadMidnightMs(nowMs);
  if (policy.dailyLimit !== null && dailyUsedCount >= policy.dailyLimit) {
    return {
      allowed: false,
      reason: 'daily_limit_reached',
      code: 'resource-exhausted',
      dailyLimit: policy.dailyLimit,
      dailyUsedCount,
      dailyRemaining: 0,
      resetAtMs,
      resetAtIso: new Date(resetAtMs).toISOString(),
      messageAr: 'وصلت إلى الحد المسموح لنشر العقارات اليوم. يمكنك المحاولة مجدداً بعد تجدد الحد اليومي.',
    };
  }
  if (policy.activeLimit !== null && activePropertyCount >= policy.activeLimit) {
    return {
      allowed: false,
      reason: 'active_limit_reached',
      code: 'resource-exhausted',
      activeLimit: policy.activeLimit,
      activePropertyCount,
      activeRemaining: 0,
      resetAtMs,
      resetAtIso: new Date(resetAtMs).toISOString(),
      messageAr: 'وصلت إلى الحد الأقصى لعدد العقارات النشطة في حسابك حالياً.',
    };
  }
  return {
    allowed: true,
    reason: 'within_limit',
    consumedDelta: 1,
    dailyLimit: policy.dailyLimit,
    dailyUsedCount,
    dailyRemaining: policy.dailyLimit === null ? null : Math.max(0, policy.dailyLimit - dailyUsedCount - 1),
    resetAtMs,
    resetAtIso: new Date(resetAtMs).toISOString(),
  };
}

module.exports = {
  BAGHDAD_OFFSET_MS,
  getBaghdadDayKey,
  getNextBaghdadMidnightMs,
  normalizeLimitValue,
  isOfficeAccountExempt,
  resolveEffectivePublishPolicy,
  evaluatePublishAttempt,
};
