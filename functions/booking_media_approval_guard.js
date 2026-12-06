// Shared canonical path, ownership, status, and Storage existence checks
// for venue media approval flows (approveBookingVenue, reviewBookingMedia, reviewBookingExternalMedia).
const PENDING_REVIEW_STATUSES = [
  'pending',
  'under_review',
  'review',
  'مراجعة الادارة',
  'مراجعة الإدارة',
];

const SAFE_SEGMENT = /^[A-Za-z0-9_-]{1,128}$/;
const SAFE_FILENAME = /^[A-Za-z0-9_-]+\.(jpg|png|mp4)$/;
const MIME_TO_EXT = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'video/mp4': 'mp4',
};

function isCanonicalVenueMediaPath(m, docId, expectedVenueId, expectedOwnerId) {
  if (!m || typeof m.path !== 'string') return false;
  if (!SAFE_SEGMENT.test(String(expectedVenueId || '')) || !SAFE_SEGMENT.test(String(expectedOwnerId || ''))) {
    return false;
  }
  if (m.path.includes('..') || m.path.includes('?') || m.path.includes('#')) return false;
  const venueId = m.venueId;
  const ownerId = m.ownerUid || m.ownerId;
  if (venueId !== expectedVenueId || ownerId !== expectedOwnerId) return false;

  if (m.schemaVersion === 3) {
    if (!SAFE_SEGMENT.test(String(docId || ''))) return false;
    const ext = MIME_TO_EXT[m.type];
    if (!ext) return false;
    return m.path === `booking_media_v3/${expectedVenueId}/${expectedOwnerId}/${docId}.${ext}`;
  }

  const prefix = `booking_media/${expectedVenueId}/${expectedOwnerId}/`;
  if (!m.path.startsWith(prefix)) return false;
  const filePart = m.path.slice(prefix.length);
  return SAFE_FILENAME.test(filePart);
}

/**
 * Verifies candidate pending media documents against Firebase Storage BEFORE
 * entering a Firestore transaction. Returns a Map<docId, path> of candidates
 * that are canonical, belong to expectedVenueId/expectedOwnerId, are in a
 * pending review status, and actually exist in Storage.
 */
async function verifyPendingVenueMediaInStorage({
  docs,
  venueId,
  ownerId,
  fileExistsFn,
}) {
  const verified = new Map();
  for (const item of docs || []) {
    const id = item.id;
    const m = typeof item.data === 'function' ? item.data() : item.data;
    if (!m || !PENDING_REVIEW_STATUSES.includes(m.status)) continue;
    if (!isCanonicalVenueMediaPath(m, id, venueId, ownerId)) continue;
    const exists = await fileExistsFn(m.path);
    if (exists === true) {
      verified.set(id, m.path);
    }
  }
  return verified;
}

/**
 * Pure transactional selection: given fresh docs read inside db.runTransaction
 * and the pre-verified Storage map, returns the exact doc IDs and new mediaPaths
 * to approve without duplicating existingMediaPaths or exceeding maxFiles.
 */
function selectApprovableVenueMedia({
  docs,
  venueId,
  ownerId,
  existingMediaPaths = [],
  verifiedStoragePaths,
  maxFiles = 20,
}) {
  const existing = Array.isArray(existingMediaPaths) ? [...existingMediaPaths] : [];
  const approvedMediaPaths = [];
  const approvedDocIds = [];

  for (const item of docs || []) {
    const id = item.id;
    const m = typeof item.data === 'function' ? item.data() : item.data;
    if (!m || !PENDING_REVIEW_STATUSES.includes(m.status)) continue;
    if (!isCanonicalVenueMediaPath(m, id, venueId, ownerId)) continue;
    if (!verifiedStoragePaths || verifiedStoragePaths.get(id) !== m.path) continue;

    const alreadyLinked = existing.includes(m.path) || approvedMediaPaths.includes(m.path);
    if (!alreadyLinked && existing.length + approvedMediaPaths.length >= maxFiles) {
      break;
    }
    if (!alreadyLinked) {
      approvedMediaPaths.push(m.path);
    }
    approvedDocIds.push(id);
  }

  return { approvedDocIds, approvedMediaPaths };
}

module.exports = {
  PENDING_REVIEW_STATUSES,
  isCanonicalVenueMediaPath,
  verifyPendingVenueMediaInStorage,
  selectApprovableVenueMedia,
};
