const crypto = require('crypto');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');

const ELIGIBLE_VERIFICATION_STATUSES = new Set(['verified', 'approved']);

function isBookingVideoPath(rawPath) {
  if (typeof rawPath !== 'string') return false;
  const trimmed = rawPath.trim();
  if (!trimmed) return false;
  const lower = trimmed.toLowerCase();
  const base = lower.split('?')[0];
  return (
    base.endsWith('.mp4') ||
    base.endsWith('.mov') ||
    base.endsWith('.m4v') ||
    base.endsWith('.webm') ||
    lower.includes('/videos/')
  );
}

function isPubliclyEligibleBookingVenue(venueData) {
  if (!venueData || typeof venueData !== 'object') return false;
  if (venueData.active !== true) return false;
  const verificationStatus = String(venueData.verificationStatus || '')
    .trim()
    .toLowerCase();
  return ELIGIBLE_VERIFICATION_STATUSES.has(verificationStatus);
}

function isAutoManagedBookingReel(reelData) {
  if (!reelData || typeof reelData !== 'object') return false;
  return (
    reelData.autoManaged === true || reelData.source === 'venue_media_auto'
  );
}

function extractStableMediaId(videoPath) {
  const trimmed = String(videoPath || '').trim();
  // booking_media_v3/{venueId}/{ownerUid}/{mediaId}.{ext}
  const v3Match = trimmed.match(
    /^booking_media_v3\/[^/]+\/[^/]+\/([A-Za-z0-9._-]+)\.[A-Za-z0-9]+$/
  );
  if (v3Match && v3Match[1]) return v3Match[1];
  // booking_media/{venueId}/{ownerUid}/{fileName} or any other path
  return crypto.createHash('sha256').update(trimmed).digest('hex').slice(0, 16);
}

function buildBookingVenueReelId(venueId, videoPath) {
  const cleanVenueId = String(venueId || '')
    .trim()
    .replace(/[^A-Za-z0-9_-]/g, '_');
  const safeVenuePart =
    cleanVenueId.length > 80
      ? `${cleanVenueId.slice(0, 63)}_${crypto
          .createHash('sha256')
          .update(cleanVenueId)
          .digest('hex')
          .slice(0, 16)}`
      : cleanVenueId;
  const stableKey = extractStableMediaId(videoPath)
    .replace(/[^A-Za-z0-9_-]/g, '_')
    .slice(0, 50);
  return `venue_${safeVenuePart}_${stableKey}`;
}

function extractVenueVideoPaths(mediaPaths) {
  if (!Array.isArray(mediaPaths)) return [];
  const seen = new Set();
  const result = [];
  for (const raw of mediaPaths) {
    if (typeof raw !== 'string') continue;
    const trimmed = raw.trim();
    if (!trimmed || seen.has(trimmed)) continue;
    if (isBookingVideoPath(trimmed)) {
      seen.add(trimmed);
      result.push(trimmed);
    }
  }
  return result;
}

function extractVenueThumbnailUrl(mediaPaths) {
  if (!Array.isArray(mediaPaths)) return null;
  for (const raw of mediaPaths) {
    if (typeof raw !== 'string') continue;
    const trimmed = raw.trim();
    if (trimmed && !isBookingVideoPath(trimmed)) {
      return trimmed;
    }
  }
  return null;
}

function normalizeStringArray(value) {
  if (!Array.isArray(value)) return [];
  return value.map((item) => (typeof item === 'string' ? item.trim() : ''));
}

function hasRelevantVenueReelChange(beforeData, afterData) {
  if (!beforeData || !afterData) return true;
  if (Boolean(beforeData.active) !== Boolean(afterData.active)) return true;
  const beforeStatus = String(beforeData.verificationStatus || '')
    .trim()
    .toLowerCase();
  const afterStatus = String(afterData.verificationStatus || '')
    .trim()
    .toLowerCase();
  if (beforeStatus !== afterStatus) return true;

  const beforePaths = normalizeStringArray(beforeData.mediaPaths);
  const afterPaths = normalizeStringArray(afterData.mediaPaths);
  if (beforePaths.length !== afterPaths.length) return true;
  for (let i = 0; i < beforePaths.length; i += 1) {
    if (beforePaths[i] !== afterPaths[i]) return true;
  }

  const scalarFields = [
    'name',
    'description',
    'category',
    'location',
    'price',
    'deposit',
    'ownerId',
    'ownerUid',
  ];
  for (const field of scalarFields) {
    if (beforeData[field] !== afterData[field]) return true;
  }
  return false;
}

function buildBookingReelMetadataPayload({
  venueId,
  venueData,
  videoPath,
  mediaId,
  allMediaPaths,
  FieldValueImpl = FieldValue,
}) {
  const venueName = String(venueData?.name || '').trim() || 'مكان للإيجار';
  const description = String(venueData?.description || '').trim();
  const category = String(venueData?.category || '').trim() || 'chalet';
  const location = String(venueData?.location || '').trim() || 'الأنبار';
  const ownerId = String(venueData?.ownerId || venueData?.ownerUid || '').trim();
  const price =
    typeof venueData?.price === 'number' && Number.isFinite(venueData.price)
      ? Math.round(venueData.price)
      : 0;
  const deposit =
    typeof venueData?.deposit === 'number' && Number.isFinite(venueData.deposit)
      ? Math.round(venueData.deposit)
      : null;
  const thumbnailUrl = extractVenueThumbnailUrl(
    allMediaPaths || venueData?.mediaPaths
  );

  return {
    venueId: String(venueId).trim(),
    ownerId,
    title: venueName,
    description,
    venueName,
    category,
    location,
    price,
    deposit,
    videoUrl: videoPath,
    thumbnailUrl,
    mediaPath: videoPath,
    mediaId: mediaId || extractStableMediaId(videoPath),
    source: 'venue_media_auto',
    autoManaged: true,
    updatedAt: FieldValueImpl.serverTimestamp(),
  };
}

/**
 * Writes (idempotently) auto-managed booking_reels documents inside an existing
 * Firestore transaction. Caller MUST pre-read `existingSnapsByReelId` before
 * any writes in the transaction.
 */
function writeBookingVenueReelsInTx({
  tx,
  db,
  venueId,
  venueData,
  videoPaths,
  allMediaPaths,
  existingSnapsByReelId,
  mediaIdByPath = {},
  FieldValueImpl = FieldValue,
}) {
  if (!isPubliclyEligibleBookingVenue(venueData)) {
    return { created: 0, updated: 0, reactivated: 0, reelIds: [] };
  }
  const cleanVideos = extractVenueVideoPaths(videoPaths);
  if (cleanVideos.length === 0) {
    return { created: 0, updated: 0, reactivated: 0, reelIds: [] };
  }

  let created = 0;
  let updated = 0;
  let reactivated = 0;
  const reelIds = [];

  for (const videoPath of cleanVideos) {
    const reelId = buildBookingVenueReelId(venueId, videoPath);
    const reelRef = db.doc(`booking_reels/${reelId}`);
    const existingSnap = existingSnapsByReelId.get(reelId);
    const metadata = buildBookingReelMetadataPayload({
      venueId,
      venueData,
      videoPath,
      mediaId: mediaIdByPath[videoPath] || extractStableMediaId(videoPath),
      allMediaPaths: allMediaPaths || venueData.mediaPaths,
      FieldValueImpl,
    });

    if (existingSnap && existingSnap.exists) {
      const existingData = existingSnap.data() || {};
      const patch = { ...metadata };
      // Reactivate auto-managed reel if it was previously deactivated by sync,
      // while strictly preserving counters and createdAt.
      if (
        isAutoManagedBookingReel(existingData) &&
        existingData.active !== true &&
        existingData.deactivatedReason
      ) {
        patch.active = true;
        patch.deactivatedReason = FieldValueImpl.delete();
        reactivated += 1;
      }
      tx.set(reelRef, patch, { merge: true });
      updated += 1;
    } else {
      tx.set(reelRef, {
        ...metadata,
        active: true,
        isSponsored: false,
        likesCount: 0,
        commentsCount: 0,
        sharesCount: 0,
        viewsCount: 0,
        createdAt: FieldValueImpl.serverTimestamp(),
      });
      created += 1;
    }
    reelIds.push(reelId);
  }

  return { created, updated, reactivated, reelIds };
}

/**
 * Concurrency-safe transactional sync for a booking_venues/{venueId} document.
 * - Creates/updates/reactivates auto-managed reels for eligible videos.
 * - Deactivates (active: false, preserving history & counters) auto-managed reels
 *   when the venue is deleted, deactivated, rejected, or when a video is removed.
 */
async function syncBookingVenueReelsForVenue({
  db = getFirestore(),
  venueId,
  FieldValueImpl = FieldValue,
}) {
  const cleanVenueId = String(venueId || '').trim();
  if (!cleanVenueId) {
    return { created: 0, updated: 0, reactivated: 0, deactivated: 0, reelIds: [] };
  }

  const venueRef = db.doc(`booking_venues/${cleanVenueId}`);
  return db.runTransaction(async (tx) => {
    const venueSnap = await tx.get(venueRef);
    const existingVenueReelsSnap = await tx.get(
      db.collection('booking_reels').where('venueId', '==', cleanVenueId)
    );

    const existingSnapsByReelId = new Map();
    for (const doc of existingVenueReelsSnap.docs) {
      existingSnapsByReelId.set(doc.id, doc);
    }

    const venueExists = venueSnap.exists;
    const venueData = venueExists ? venueSnap.data() : null;
    const venueEligible = venueExists && isPubliclyEligibleBookingVenue(venueData);
    const videoPaths = venueEligible
      ? extractVenueVideoPaths(venueData.mediaPaths)
      : [];

    // Pre-read any deterministic reel docs not yet returned by the venueId query.
    for (const videoPath of videoPaths) {
      const reelId = buildBookingVenueReelId(cleanVenueId, videoPath);
      if (!existingSnapsByReelId.has(reelId)) {
        const snap = await tx.get(db.doc(`booking_reels/${reelId}`));
        existingSnapsByReelId.set(reelId, snap);
      }
    }

    // All transaction reads complete; execute writes below.
    let deactivated = 0;
    if (!venueEligible) {
      const reason = !venueExists ? 'venue_deleted' : 'venue_ineligible';
      for (const doc of existingVenueReelsSnap.docs) {
        const data = doc.data() || {};
        if (!isAutoManagedBookingReel(data)) continue;
        if (data.active !== false || data.deactivatedReason !== reason) {
          tx.set(
            doc.ref,
            {
              active: false,
              deactivatedReason: reason,
              updatedAt: FieldValueImpl.serverTimestamp(),
            },
            { merge: true }
          );
          deactivated += 1;
        }
      }
      return {
        created: 0,
        updated: 0,
        reactivated: 0,
        deactivated,
        reelIds: [],
      };
    }

    const activeVideoSet = new Set(videoPaths);
    for (const doc of existingVenueReelsSnap.docs) {
      const data = doc.data() || {};
      if (!isAutoManagedBookingReel(data)) continue;
      const storedPath = String(data.mediaPath || data.videoUrl || '').trim();
      if (storedPath && !activeVideoSet.has(storedPath)) {
        if (data.active !== false || data.deactivatedReason !== 'media_removed') {
          tx.set(
            doc.ref,
            {
              active: false,
              deactivatedReason: 'media_removed',
              updatedAt: FieldValueImpl.serverTimestamp(),
            },
            { merge: true }
          );
          deactivated += 1;
        }
      }
    }

    const writeResult = writeBookingVenueReelsInTx({
      tx,
      db,
      venueId: cleanVenueId,
      venueData,
      videoPaths,
      allMediaPaths: venueData.mediaPaths,
      existingSnapsByReelId,
      FieldValueImpl,
    });

    return { ...writeResult, deactivated };
  });
}

const syncOptions = {
  document: 'booking_venues/{venueId}',
  region: 'us-central1',
  timeoutSeconds: 30,
  maxInstances: 5,
  memory: '256MiB',
};

exports.syncBookingVenueReels = onDocumentWritten(
  syncOptions,
  async (event) => {
    const venueId = event.params?.venueId;
    if (!venueId) return null;

    const beforeData = event.data?.before?.exists
      ? event.data.before.data()
      : null;
    const afterData = event.data?.after?.exists
      ? event.data.after.data()
      : null;

    if (!hasRelevantVenueReelChange(beforeData, afterData)) {
      return { skipped: true, reason: 'no_relevant_change' };
    }

    const beforeEligible = isPubliclyEligibleBookingVenue(beforeData);
    const afterEligible = isPubliclyEligibleBookingVenue(afterData);
    if (!beforeEligible && !afterEligible) {
      return { skipped: true, reason: 'venue_not_eligible' };
    }

    return syncBookingVenueReelsForVenue({ venueId });
  }
);

exports.isBookingVideoPath = isBookingVideoPath;
exports.isPubliclyEligibleBookingVenue = isPubliclyEligibleBookingVenue;
exports.isAutoManagedBookingReel = isAutoManagedBookingReel;
exports.extractStableMediaId = extractStableMediaId;
exports.buildBookingVenueReelId = buildBookingVenueReelId;
exports.extractVenueVideoPaths = extractVenueVideoPaths;
exports.extractVenueThumbnailUrl = extractVenueThumbnailUrl;
exports.hasRelevantVenueReelChange = hasRelevantVenueReelChange;
exports.writeBookingVenueReelsInTx = writeBookingVenueReelsInTx;
exports.syncBookingVenueReelsForVenue = syncBookingVenueReelsForVenue;
