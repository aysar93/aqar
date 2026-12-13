'use strict';

// ============================================================================
// Aqarat Al-Anbar — Representatives System Business Policy (Pure Deterministic)
// ============================================================================

const ACTIVITY_TYPES = Object.freeze(['office', 'chalet', 'farm', 'hall']);

const REP_STATUSES = Object.freeze([
  'active',
  'suspended',
  'inactive',
  'terminated',
  'pending_activation',
]);

const LEAD_STATUSES = Object.freeze([
  'new',
  'awaiting_contact',
  'awaiting_owner_confirmation',
  'awaiting_data_completion',
  'completed',
  'under_admin_review',
  'approved',
  'published',
  'rejected',
  'cancelled',
]);

// Statuses a representative is allowed to transition their own lead into.
// Final/approval/publication states are strictly server/admin controlled.
const REP_ALLOWED_LEAD_STATUSES = Object.freeze([
  'new',
  'awaiting_contact',
  'awaiting_owner_confirmation',
  'awaiting_data_completion',
  'cancelled',
]);

const ATTRIBUTION_STATUSES = Object.freeze([
  'pending',
  'owner_confirmed',
  'admin_verified',
  'needs_info',
  'disputed',
  'reassigned',
  'rejected',
  'expired',
]);

const COMMISSION_STATUSES = Object.freeze([
  'NotEligible',
  'PendingAttributionVerification',
  'Eligible',
  'UnderReview',
  'Approved',
  'Rejected',
  'Paid',
]);

const ALLOWED_COMMISSION_TRANSITIONS = Object.freeze({
  NotEligible: ['PendingAttributionVerification', 'Eligible'],
  PendingAttributionVerification: ['Eligible', 'Rejected', 'UnderReview'],
  Eligible: ['UnderReview', 'Approved', 'Rejected'],
  UnderReview: ['Approved', 'Rejected', 'Eligible'],
  Approved: ['Paid', 'UnderReview'],
  Rejected: ['UnderReview'],
  Paid: [],
});

const DISPUTE_STATUSES = Object.freeze([
  'open',
  'under_review',
  'resolved_original',
  'resolved_reassigned',
  'resolved_split',
  'rejected',
]);

const DEFAULT_COMMISSION_RATES = Object.freeze({
  office: 5000,
  chalet: 7500,
  farm: 7500,
  hall: 10000,
});

const DEFAULT_ENABLED_TYPES = Object.freeze({
  office: true,
  chalet: true,
  farm: true,
  hall: true,
});

const SHORT_CODE_ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';

const DEFAULT_SETTINGS = Object.freeze({
  currency: 'IQD',
  rateVersion: 1,
  commissionRates: DEFAULT_COMMISSION_RATES,
  enabledTypes: DEFAULT_ENABLED_TYPES,
  effectiveFromMs: 0,
  defaultMonthlyTarget: 30,
  trialDays: 30,
  initialRepCount: 2,
  unverifiedLeadProtectionHours: 48,
  verifiedLeadProtectionDays: 14,
  staleFollowUpDays: 7,
  maxLeadsPerHour: 20,
  maxVisitsPerHour: 40,
  referralBaseUrl: 'https://aysar93.github.io/aqar-pages/ref/',
});

const DEFAULT_AREAS = Object.freeze([
  { id: 'ramadi', nameAr: 'الرمادي', nameEn: 'Ramadi', active: true },
  { id: 'fallujah', nameAr: 'الفلوجة', nameEn: 'Fallujah', active: true },
  { id: 'hit', nameAr: 'هيت', nameEn: 'Hit', active: true },
  { id: 'haditha', nameAr: 'حديثة', nameEn: 'Haditha', active: true },
  { id: 'habbaniyah', nameAr: 'الحبانية', nameEn: 'Habbaniyah', active: true },
  { id: 'khaldiyah', nameAr: 'الخالدية', nameEn: 'Khaldiyah', active: true },
]);

function toEnglishDigits(input) {
  return String(input || '')
    .replace(/[\u0660-\u0669]/g, ch => String.fromCharCode(ch.charCodeAt(0) - 0x0660 + 48))
    .replace(/[\u06F0-\u06F9]/g, ch => String.fromCharCode(ch.charCodeAt(0) - 0x06F0 + 48));
}

function normalizeIraqiPhone(raw) {
  if (typeof raw !== 'string') return null;
  const cleaned = toEnglishDigits(raw.trim());
  if (!cleaned || cleaned.length > 50) return null;
  if (/[a-zA-Z\u0600-\u06FF]/.test(cleaned)) return null;
  const compact = cleaned.replace(/[\s\-()]/g, '');
  if (/^07[3-9]\d{8}$/.test(compact)) return `+964${compact.slice(1)}`;
  if (/^\+9640?7[3-9]\d{8}$/.test(compact)) {
    return `+964${compact.replace(/^\+9640?/, '')}`;
  }
  if (/^009640?7[3-9]\d{8}$/.test(compact)) {
    return `+964${compact.replace(/^009640?/, '')}`;
  }
  if (/^9640?7[3-9]\d{8}$/.test(compact)) {
    return `+964${compact.replace(/^9640?/, '')}`;
  }
  if (/^7[3-9]\d{8}$/.test(compact)) return `+964${compact}`;
  return null;
}

function normalizeArabicText(raw) {
  if (typeof raw !== 'string') return '';
  return toEnglishDigits(raw)
    .toLowerCase()
    .replace(/[\u064B-\u065F\u0670\u0640]/g, '') // diacritics & tatweel
    .replace(/[أإآٱ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .replace(/ة/g, 'ه')
    .replace(/[^\p{L}\p{N}\s]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function normalizeActivityType(raw) {
  const s = String(raw || '').trim().toLowerCase();
  if (ACTIVITY_TYPES.includes(s)) return s;
  if (s === 'real_estate_office' || s === 'مكتب عقاري' || s === 'مكتب') return 'office';
  if (s === 'شاليه') return 'chalet';
  if (s === 'مزرعة' || s === 'مزرعه') return 'farm';
  if (s === 'قاعة' || s === 'قاعه' || s === 'قاعة مناسبات') return 'hall';
  return null;
}

function haversineMeters(locA, locB) {
  if (!locA || !locB) return null;
  const lat1 = Number(locA.lat ?? locA.latitude);
  const lng1 = Number(locA.lng ?? locA.longitude);
  const lat2 = Number(locB.lat ?? locB.latitude);
  const lng2 = Number(locB.lng ?? locB.longitude);
  if (![lat1, lng1, lat2, lng2].every(Number.isFinite)) return null;
  const R = 6371000;
  const toRad = d => (d * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function tokenSimilarity(a, b) {
  if (!a || !b) return 0;
  if (a === b) return 1;
  const setA = new Set(a.split(' ').filter(Boolean));
  const setB = new Set(b.split(' ').filter(Boolean));
  if (!setA.size || !setB.size) return 0;
  let inter = 0;
  for (const t of setA) if (setB.has(t)) inter++;
  return inter / Math.max(setA.size, setB.size);
}

/**
 * Multi-factor duplicate detection between an incoming lead and an existing
 * lead or published activity.
 *
 * CRITICAL BUSINESS RULE:
 * - One owner CAN own MULTIPLE DISTINCT activities (e.g. 2 chalets, 1 farm, 1 hall).
 * - Phone alone or ownerUid alone does NOT mark a different activity as duplicate.
 * - Duplicate requires same activityType AND matching identity signals
 *   (same normalized activityName, or very close name + same phone/owner/area/geo).
 */
function evaluateDuplicateMatch(incoming, existing) {
  const incType = normalizeActivityType(incoming.activityType);
  const exType = normalizeActivityType(existing.activityType);
  if (!incType || !exType || incType !== exType) {
    return { isDuplicate: false, score: 0, reasons: [] };
  }

  const incName = normalizeArabicText(incoming.activityName);
  const exName = normalizeArabicText(existing.activityName);
  const incPhone = normalizeIraqiPhone(incoming.phone) || '';
  const exPhone = normalizeIraqiPhone(existing.phone) || '';
  const incArea = normalizeArabicText(incoming.areaId || incoming.area || '');
  const exArea = normalizeArabicText(existing.areaId || existing.area || '');
  const incAddr = normalizeArabicText(incoming.address || '');
  const exAddr = normalizeArabicText(existing.address || '');
  const sameOwnerUid =
    !!incoming.linkedOwnerUid &&
    !!existing.linkedOwnerUid &&
    incoming.linkedOwnerUid === existing.linkedOwnerUid;

  const nameSim = tokenSimilarity(incName, exName);
  const addrSim = tokenSimilarity(incAddr, exAddr);
  const distM = haversineMeters(incoming.location, existing.location);
  const samePhone = !!incPhone && !!exPhone && incPhone === exPhone;
  const sameArea = !!incArea && !!exArea && incArea === exArea;

  let score = 0;
  const reasons = [];

  if (incName && exName && incName === exName) {
    score += 55;
    reasons.push('exact_activity_name');
  } else if (nameSim >= 0.75) {
    score += 40;
    reasons.push('similar_activity_name');
  }

  if (samePhone) {
    score += 30;
    reasons.push('same_phone');
  }
  if (sameOwnerUid) {
    score += 30;
    reasons.push('same_owner_uid');
  }
  if (sameArea) {
    score += 15;
    reasons.push('same_area');
  }
  if (addrSim >= 0.7) {
    score += 20;
    reasons.push('similar_address');
  }
  if (distM !== null && distM <= 120) {
    score += 35;
    reasons.push('close_geo_location');
  }

  // Must have activity-level identity match (not just same owner/phone with different venue name)
  const hasActivityIdentity =
    reasons.includes('exact_activity_name') ||
    reasons.includes('similar_activity_name') ||
    reasons.includes('close_geo_location') ||
    (reasons.includes('similar_address') && (samePhone || sameOwnerUid));

  const isDuplicate = hasActivityIdentity && score >= 70;
  return { isDuplicate, score, reasons };
}

function isLeadProtectionActive(lead, settings = DEFAULT_SETTINGS, nowMs = Date.now()) {
  if (!lead) return false;
  if (['cancelled', 'rejected'].includes(lead.leadStatus)) return false;
  if (['published', 'approved', 'under_admin_review', 'completed'].includes(lead.leadStatus)) {
    return true;
  }
  if (lead.protectionExpiresAt && Number.isFinite(Number(lead.protectionExpiresAt))) {
    return Number(lead.protectionExpiresAt) > nowMs;
  }
  const createdMs = Number(lead.createdAtMs || 0);
  if (!createdMs) return true;
  const isVerified =
    lead.attributionStatus === 'owner_confirmed' ||
    lead.attributionStatus === 'admin_verified' ||
    lead.phoneVerificationStatus === 'verified';
  const windowMs = isVerified
    ? (Number(settings.verifiedLeadProtectionDays) || 14) * 86400000
    : (Number(settings.unverifiedLeadProtectionHours) || 48) * 3600000;
  return createdMs + windowMs > nowMs;
}

function computeProtectionExpiryMs(verified, settings = DEFAULT_SETTINGS, fromMs = Date.now()) {
  const windowMs = verified
    ? (Number(settings.verifiedLeadProtectionDays) || 14) * 86400000
    : (Number(settings.unverifiedLeadProtectionHours) || 48) * 3600000;
  return fromMs + windowMs;
}

function resolveCommissionAmount(activityType, settings = DEFAULT_SETTINGS, nowMs = Date.now()) {
  const type = normalizeActivityType(activityType);
  if (!type) throw new Error('نوع النشاط غير صالح لحساب العمولة');

  // If a scheduled future tariff has now reached its effectiveFromMs, apply it cleanly
  const pending = settings?.pendingTariff;
  const usePending =
    pending &&
    typeof pending === 'object' &&
    Number.isFinite(Number(pending.effectiveFromMs)) &&
    Number(pending.effectiveFromMs) <= nowMs;

  const activeSource = usePending ? pending : settings;
  const enabledTypes = {
    ...DEFAULT_ENABLED_TYPES,
    ...(activeSource?.enabledTypes || {}),
  };
  const version =
    Number.isInteger(activeSource?.rateVersion) && activeSource.rateVersion > 0
      ? activeSource.rateVersion
      : (Number.isInteger(settings?.rateVersion) && settings.rateVersion > 0
          ? settings.rateVersion
          : 1);
  const currency = String(settings?.currency || 'IQD');

  if (enabledTypes[type] === false) {
    return {
      enabled: false,
      activityType: type,
      commissionAmount: 0,
      currency,
      commissionRateVersion: version,
    };
  }

  const rates = activeSource?.commissionRates || settings?.commissionRates || DEFAULT_COMMISSION_RATES;
  const amount = Number(rates[type]);
  if (!Number.isSafeInteger(amount) || amount <= 0) {
    throw new Error(`تعرفة العمولة غير مضبوطة للنشاط: ${type}`);
  }
  return {
    enabled: true,
    activityType: type,
    commissionAmount: amount,
    currency,
    commissionRateVersion: version,
  };
}

function canTransitionCommission(fromStatus, toStatus) {
  const allowed = ALLOWED_COMMISSION_TRANSITIONS[fromStatus];
  return Array.isArray(allowed) && allowed.includes(toStatus);
}

function monthKeyFromMs(ms = Date.now()) {
  // Baghdad UTC+03:00
  const d = new Date(ms + 180 * 60000);
  const y = d.getUTCFullYear();
  const m = String(d.getUTCMonth() + 1).padStart(2, '0');
  return `${y}-${m}`;
}

function validateReferralCodeFormat(raw) {
  if (typeof raw !== 'string') return null;
  const code = raw.trim().toUpperCase();
  // Support both new short unambiguous codes (R-7K9P2) and legacy codes (REP-XXXXXX)
  if (/^R-[2-9A-HJ-NP-Z]{4,8}$/.test(code)) return code;
  if (/^REP-[A-Z0-9]{4,12}$/.test(code)) return code;
  return null;
}

module.exports = {
  ACTIVITY_TYPES,
  REP_STATUSES,
  LEAD_STATUSES,
  REP_ALLOWED_LEAD_STATUSES,
  ATTRIBUTION_STATUSES,
  COMMISSION_STATUSES,
  ALLOWED_COMMISSION_TRANSITIONS,
  DISPUTE_STATUSES,
  DEFAULT_COMMISSION_RATES,
  DEFAULT_ENABLED_TYPES,
  SHORT_CODE_ALPHABET,
  DEFAULT_SETTINGS,
  DEFAULT_AREAS,
  toEnglishDigits,
  normalizeIraqiPhone,
  normalizeArabicText,
  normalizeActivityType,
  haversineMeters,
  tokenSimilarity,
  evaluateDuplicateMatch,
  isLeadProtectionActive,
  computeProtectionExpiryMs,
  resolveCommissionAmount,
  canTransitionCommission,
  monthKeyFromMs,
  validateReferralCodeFormat,
};
