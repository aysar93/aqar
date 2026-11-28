const { getStorage } = require('firebase-admin/storage');

/**
 * Resolves the active Firebase Storage bucket for booking services.
 * In production (`aqar-9f3f9`), the active media bucket is `aqar-9f3f9-media-canary`
 * unless explicitly overridden via `MEDIA_STORAGE_BUCKET`.
 * In emulators / staging projects, falls back to the default configured bucket.
 */
function bookingStorageBucket() {
  const explicit = String(process.env.MEDIA_STORAGE_BUCKET || '').trim();
  if (explicit) return getStorage().bucket(explicit);
  const projectId = String(process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || '').trim();
  if (projectId === 'aqar-9f3f9') {
    return getStorage().bucket('aqar-9f3f9-media-canary');
  }
  return getStorage().bucket();
}

module.exports = { bookingStorageBucket };
