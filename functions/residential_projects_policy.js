'use strict';

/**
 * Pure policy, validation, anti-contact-leakage, state machine, and commission
 * helpers for the Residential Projects & Central Mediation System (G59).
 */

const PROJECT_STATUSES = Object.freeze([
  'draft',
  'pending_review',
  'published',
  'paused',
  'hidden',
  'archived',
]);

const UNIT_TYPES = Object.freeze([
  'apartment',
  'villa',
  'house',
  'land',
  'shop',
  'office',
  'other',
]);

const UNIT_STATUSES = Object.freeze([
  'available',
  'requested',
  'temp_reserved',
  'pending_reservation_approval',
  'reserved',
  'under_sale',
  'sold',
  'unlisted',
  'paused',
]);

const REQUEST_TYPES = Object.freeze([
  'inquiry',
  'buy',
  'reserve',
  'viewing',
  'quote',
]);

const RESERVATION_STATUSES = Object.freeze([
  'temp_reserved',
  'pending_admin_approval',
  'approved',
  'rejected',
  'expired',
  'cancelled',
  'converted_to_sale',
]);

const SALE_STATUSES = Object.freeze([
  'draft',
  'pending_admin_approval',
  'approved',
  'contract_signed',
  'completed',
  'rejected',
  'cancelled',
]);

const COMMISSION_STATUSES = Object.freeze([
  'expected',
  'due',
  'collected',
  'overdue',
  'cancelled',
]);

const DOCUMENT_TYPES = Object.freeze([
  'owner_id',
  'ownership_deed',
  'building_permit',
  'official_approval',
  'master_plan',
  'mediation_contract',
  'sale_contract',
  'handover_document',
]);

const DOCUMENT_STATUSES = Object.freeze([
  'not_submitted',
  'pending_review',
  'needs_completion',
  'approved',
  'rejected',
  'expired',
]);

const APPOINTMENT_TYPES = Object.freeze([
  'project_viewing',
  'unit_viewing',
  'project_discussion',
  'offer_or_purchase_discussion',
]);

const APPOINTMENT_STATUSES = Object.freeze([
  'pending_review',
  'confirmed',
  'alternative_proposed',
  'customer_confirmation_pending',
  'rescheduled',
  'completed',
  'cancelled_by_customer',
  'cancelled_by_admin',
  'rejected',
  'no_show',
]);

function isValidAppointmentDate(dateStr) {
  const s = String(dateStr || '').trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(s)) return false;
  const [y, m, d] = s.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  return dt.getUTCFullYear() === y && dt.getUTCMonth() === m - 1 && dt.getUTCDate() === d;
}

function isValidAppointmentTime(timeStr) {
  const s = String(timeStr || '').trim();
  if (!/^\d{2}:\d{2}$/.test(s)) return false;
  const [h, m] = s.split(':').map(Number);
  return h >= 0 && h <= 23 && m >= 0 && m <= 59;
}

function canAppointmentTransition(fromStatus, toStatus) {
  const transitions = {
    pending_review: ['confirmed', 'alternative_proposed', 'customer_confirmation_pending', 'rejected', 'cancelled_by_customer', 'cancelled_by_admin'],
    alternative_proposed: ['customer_confirmation_pending', 'rescheduled', 'confirmed', 'cancelled_by_customer', 'cancelled_by_admin', 'rejected'],
    customer_confirmation_pending: ['rescheduled', 'confirmed', 'cancelled_by_customer', 'cancelled_by_admin', 'rejected'],
    confirmed: ['rescheduled', 'completed', 'no_show', 'cancelled_by_customer', 'cancelled_by_admin'],
    rescheduled: ['rescheduled', 'completed', 'no_show', 'cancelled_by_customer', 'cancelled_by_admin'],
    completed: [],
    cancelled_by_customer: [],
    cancelled_by_admin: [],
    rejected: [],
    no_show: [],
  };
  return Array.isArray(transitions[fromStatus]) && transitions[fromStatus].includes(toStatus);
}

function sanitizeAppointmentForOwner(apptData) {
  if (!apptData || typeof apptData !== 'object') return null;
  const copy = { ...apptData };
  delete copy.customerUid;
  delete copy.customerName;
  delete copy.customerPhone;
  delete copy.customerEmail;
  delete copy.customerNotes;
  delete copy.adminNotes;
  delete copy.internalNotes;
  return copy;
}

// Asia/Baghdad is permanently UTC+3 (no DST)
const BAGHDAD_UTC_OFFSET_MS = 3 * 60 * 60 * 1000;

function baghdadDateTimeToUtcMs(dateStr, timeStr) {
  if (!isValidAppointmentDate(dateStr) || !isValidAppointmentTime(timeStr)) {
    return null;
  }
  const [y, m, d] = String(dateStr).trim().split('-').map(Number);
  const [hh, mm] = String(timeStr).trim().split(':').map(Number);
  return Date.UTC(y, m - 1, d, hh, mm, 0, 0) - BAGHDAD_UTC_OFFSET_MS;
}

function computeAppointmentReminderWindow(confirmedDate, confirmedTime, leadMinutes = 120) {
  const appointmentAtMs = baghdadDateTimeToUtcMs(confirmedDate, confirmedTime);
  if (!Number.isFinite(appointmentAtMs)) return null;
  const clampedLead = Math.max(15, Math.min(1440, Number(leadMinutes) || 120));
  return {
    appointmentAtMs,
    reminderDueAtMs: appointmentAtMs - clampedLead * 60 * 1000,
    leadMinutes: clampedLead,
  };
}

function isAppointmentReminderDue(appt, nowMs, leadMinutes = 120) {
  if (!appt || typeof appt !== 'object') return false;
  if (!['confirmed', 'rescheduled'].includes(appt.status)) return false;
  if (!['pending', 'failed_retryable'].includes(appt.reminderStatus || 'pending')) return false;
  if (Number(appt.reminderAttempts || 0) >= 3) return false;
  const appointmentAtMs = Number.isFinite(Number(appt.appointmentAtMs))
    ? Number(appt.appointmentAtMs)
    : baghdadDateTimeToUtcMs(appt.confirmedDate, appt.confirmedTime);
  if (!Number.isFinite(appointmentAtMs)) return false;
  const clampedLead = Math.max(15, Math.min(1440, Number(leadMinutes) || 120));
  const dueAtMs = appointmentAtMs - clampedLead * 60 * 1000;
  return nowMs >= dueAtMs && nowMs < appointmentAtMs;
}

function normalizeArabicDigits(input) {
  const s = String(input || '');
  return s
    .replace(/[\u0660-\u0669]/g, (ch) => String(ch.charCodeAt(0) - 0x0660))
    .replace(/[\u06F0-\u06F9]/g, (ch) => String(ch.charCodeAt(0) - 0x06F0));
}

/**
 * Multi-layer detector for phone numbers, emails, WhatsApp, and social links
 * in mediation text, offers, notes, and attachment filenames.
 */
function detectContactLeakage(text, filename = '') {
  const combinedRaw = `${String(text || '')} ${String(filename || '')}`
    .replace(/[\u200B-\u200F\u202A-\u202E\uFEFF]/g, '');
  const normalized = normalizeArabicDigits(combinedRaw);
  const reasons = [];

  // 1. Email addresses
  if (/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/i.test(normalized)) {
    reasons.push('email_detected');
  }

  // 2. WhatsApp / Telegram / Social URLs & handles
  if (/(?:wa\.me|whatsapp\.com|api\.whatsapp|t\.me|telegram\.me|instagram\.com|facebook\.com|fb\.com|tiktok\.com|snapchat\.com|viber)/i.test(normalized)) {
    reasons.push('social_or_messenger_link_detected');
  }

  // 2b. Personal websites / external URLs
  if (/(?:https?:\/\/|www\.)[^\s]+|\b[a-zA-Z0-9-]{2,}\.(?:com|net|org|iq|me|io|co|info|biz)\b/i.test(normalized)) {
    if (!reasons.includes('social_or_messenger_link_detected')) {
      reasons.push('external_url_detected');
    }
  }

  // 3. Explicit Iraqi / international phone patterns (including obfuscated separators)
  if (/(?:\+?964|00964|07)[0-9\s\-().*/•·—_|,]{7,18}/.test(normalized)) {
    reasons.push('iraqi_phone_detected');
  }

  // 3b. Spelled-out Iraqi phone prefixes
  if (/(?:صفر\s*سبع[ةه]|zero\s*seven)/i.test(normalized)) {
    if (!reasons.includes('iraqi_phone_detected')) {
      reasons.push('spelled_phone_detected');
    }
  }

  // 4. Generic long digit sequences (obfuscated with spaces/symbols)
  const digitsCollapsed = normalized.replace(/[\s\-()._*/•·—|,]/g, '');
  if (/(?<!\d)(?:\+?\d{9,15})(?!\d)/.test(digitsCollapsed)) {
    const matches = digitsCollapsed.match(/\+?\d{9,15}/g) || [];
    const suspicious = matches.some((m) => {
      const clean = m.replace(/^\+/, '');
      if (clean.startsWith('07') || clean.startsWith('964') || clean.startsWith('00964')) return true;
      if (clean.length >= 10 && !/^[1-9]0{8,}$/.test(clean)) return true;
      return false;
    });
    if (suspicious && !reasons.includes('iraqi_phone_detected')) {
      reasons.push('phone_number_pattern_detected');
    }
  }

  // 5. Explicit social handle
  if (/@[a-zA-Z0-9_]{3,}/.test(normalized) && !reasons.includes('email_detected')) {
    reasons.push('social_handle_detected');
  }

  return {
    blocked: reasons.length > 0,
    reasons,
  };
}

function sanitizeNotificationText(text) {
  const raw = String(text || '').trim();
  const check = detectContactLeakage(raw);
  if (check.blocked) {
    return 'لديك تحديث جديد في نظام المشاريع السكنية عبر عقارات الأنبار.';
  }
  return raw;
}

/**
 * Computes brokerage commission strictly from an approved commission agreement.
 * Never invents default rates or auto-applies short-stay deposit/rep tariffs.
 */
function calculateProjectCommission(agreedPrice, agreement) {
  const price = Number(agreedPrice);
  if (!Number.isFinite(price) || price <= 0) {
    throw new Error('invalid_agreed_price');
  }
  if (!agreement || typeof agreement !== 'object') {
    throw new Error('missing_commission_agreement');
  }
  const type = String(agreement.commissionType || '').trim();
  const discount = Math.max(0, Number(agreement.discountAmount || 0));
  const waived = agreement.isWaived === true;
  if (waived) {
    return { grossAmount: 0, discountAmount: 0, netAmount: 0, waived: true };
  }
  let gross = 0;
  if (type === 'percentage') {
    const rate = Number(agreement.ratePercent);
    if (!Number.isFinite(rate) || rate < 0 || rate > 50) {
      throw new Error('invalid_commission_rate');
    }
    gross = Math.round((price * rate) / 100);
  } else if (type === 'fixed') {
    const fixed = Number(agreement.fixedAmount);
    if (!Number.isFinite(fixed) || fixed < 0) {
      throw new Error('invalid_fixed_commission');
    }
    gross = Math.round(fixed);
  } else if (type === 'tiered') {
    const tiers = Array.isArray(agreement.tiers) ? agreement.tiers : [];
    if (tiers.length === 0) {
      throw new Error('invalid_commission_tiers');
    }
    let remaining = price;
    let prevCap = 0;
    let total = 0;
    for (const tier of tiers) {
      const rate = Number(tier && tier.ratePercent);
      if (!Number.isFinite(rate) || rate < 0 || rate > 50) {
        throw new Error('invalid_commission_rate');
      }
      const hasCap = tier && tier.upTo !== null && tier.upTo !== undefined && tier.upTo !== '';
      const cap = hasCap ? Number(tier.upTo) : Infinity;
      if (hasCap && (!Number.isFinite(cap) || cap <= prevCap)) {
        throw new Error('invalid_commission_tiers');
      }
      const slice = hasCap ? Math.min(remaining, cap - prevCap) : remaining;
      if (slice > 0) {
        total += (slice * rate) / 100;
        remaining -= slice;
      }
      if (hasCap) prevCap = cap;
      if (remaining <= 0) break;
    }
    gross = Math.round(total);
  } else {
    throw new Error('invalid_commission_type');
  }
  const net = Math.max(0, gross - Math.round(discount));
  return { grossAmount: gross, discountAmount: Math.round(discount), netAmount: net, waived: false };
}

function canUnitTransitionToReserved(currentStatus) {
  return currentStatus === 'available' || currentStatus === 'requested';
}

function canUnitTransitionToSold(currentStatus) {
  return (
    currentStatus === 'available' ||
    currentStatus === 'requested' ||
    currentStatus === 'reserved' ||
    currentStatus === 'under_sale'
  );
}

/**
 * Strips any accidental customer PII fields before returning data to Project Owner.
 */
function sanitizeRequestForOwner(reqData) {
  if (!reqData || typeof reqData !== 'object') return null;
  const copy = { ...reqData };
  delete copy.customerUid;
  delete copy.customerName;
  delete copy.customerPhone;
  delete copy.customerEmail;
  delete copy.preferredContactTime;
  delete copy.internalNotes;
  return copy;
}

module.exports = {
  PROJECT_STATUSES,
  UNIT_TYPES,
  UNIT_STATUSES,
  REQUEST_TYPES,
  RESERVATION_STATUSES,
  SALE_STATUSES,
  COMMISSION_STATUSES,
  DOCUMENT_TYPES,
  DOCUMENT_STATUSES,
  APPOINTMENT_TYPES,
  APPOINTMENT_STATUSES,
  isValidAppointmentDate,
  isValidAppointmentTime,
  canAppointmentTransition,
  sanitizeAppointmentForOwner,
  BAGHDAD_UTC_OFFSET_MS,
  baghdadDateTimeToUtcMs,
  computeAppointmentReminderWindow,
  isAppointmentReminderDue,
  normalizeArabicDigits,
  detectContactLeakage,
  sanitizeNotificationText,
  calculateProjectCommission,
  canUnitTransitionToReserved,
  canUnitTransitionToSold,
  sanitizeRequestForOwner,
};
