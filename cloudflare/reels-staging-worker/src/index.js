const STAGING_PROJECT_ID = "aqar-bookings-test-20261009";
const FORBIDDEN_PROD_PROJECT_ID = "aqar-9f3f9";
const PROD_R2_HOST = "pub-c550d5a8e7784ce0add189f2914961ed.r2.dev";
const GOOGLE_JWK_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";

const counters = {
  view: "views",
  completion: "completions",
  share: "shares",
  propertyClick: "propertyClicks",
  officeClick: "officeClicks",
  externalClick: "externalClicks",
};

const EVENT_DEDUP_WINDOWS_MS = Object.freeze({
  view: 300 * 1000,
  completion: 60 * 1000,
  share: 60 * 1000,
  propertyClick: 60 * 1000,
  officeClick: 60 * 1000,
  externalClick: 60 * 1000,
});

const EXTENSION_TO_MIME = Object.freeze({
  mp4: "video/mp4",
  mov: "video/quicktime",
  m4v: "video/x-m4v",
});

const ALLOWED_VIDEO_TYPES = new Set(Object.values(EXTENSION_TO_MIME));
const ALLOWED_EXTENSIONS = new Set(Object.keys(EXTENSION_TO_MIME));
const PENDING_UPLOAD_TTL_MS = 15 * 60 * 1000;
const CLEANUP_ORPHANS_BATCH_LIMIT = 20;

const ALLOWED_WEB_ORIGINS = new Set([
  "https://aqarat-alanbar.web.app",
  "https://aysar93.github.io",
  "https://aqar-bookings-test-20261009.web.app",
  "https://aqar-bookings-test-20261009.firebaseapp.com",
]);

const LIMITS = Object.freeze({
  adminMaxMb: 100,
  propertyMaxMb: 50,
  adminMaxBytes: 100 * 1024 * 1024,
  propertyMaxBytes: 50 * 1024 * 1024,
  minVideoBytes: 12,
  defaultMaxDurationSeconds: 30,
  minDurationSettingSeconds: 5,
  maxDurationSettingSeconds: 300,
  propertyDailyMaxCount: 5,
  propertyDailyMaxBytes: 200 * 1024 * 1024,
  propertyCooldownMs: 15 * 1000,
});

let cachedGoogleToken;
let cachedJwks;
let lastForcedJwksFetchAt = 0;

export function resetWorkerCaches() {
  cachedGoogleToken = undefined;
  cachedJwks = undefined;
  lastForcedJwksFetchAt = 0;
}

function assertStagingEnvironment(env) {
  const projectId = String(env.FIREBASE_PROJECT_ID || "").trim();
  if (!projectId || projectId === FORBIDDEN_PROD_PROJECT_ID || projectId !== STAGING_PROJECT_ID) {
    throw httpError(500, "staging_environment_misconfigured");
  }
  const publicBase = String(env.R2_PUBLIC_BASE_URL || "").trim();
  let parsedBase;
  try {
    parsedBase = new URL(publicBase);
  } catch (_) {
    throw httpError(500, "staging_r2_misconfigured");
  }
  if (parsedBase.protocol !== "https:" || parsedBase.host === PROD_R2_HOST) {
    throw httpError(500, "staging_r2_misconfigured");
  }
  return { projectId, publicBase: publicBase.replace(/\/$/, "") };
}

export default {
  async fetch(request, env) {
    const headers = corsHeaders(request);
    if (request.method === "OPTIONS") {
      const origin = request.headers.get("origin");
      if (origin && !isAllowedOrigin(origin)) {
        return new Response(null, { status: 403 });
      }
      return new Response(null, { status: 204, headers });
    }
    try {
      const { projectId } = assertStagingEnvironment(env);
      const url = new URL(request.url);
      if (request.method === "GET" && url.pathname === "/health") {
        return json(
          {
            ok: true,
            service: "aqar-reels-staging-api",
            environment: "staging",
            firebaseProjectId: projectId,
          },
          200,
          headers,
        );
      }
      if (request.method !== "POST") return json({ error: "not_found" }, 404, headers);
      if (url.pathname === "/upload") return await upload(request, env, url, headers);
      if (url.pathname === "/confirm-upload") return await confirmUpload(request, env, headers);
      if (url.pathname === "/cleanup-orphans") return await cleanupOrphans(request, env, headers);
      if (url.pathname === "/event") return await recordEvent(request, env, headers);
      if (url.pathname === "/interaction") return await interaction(request, env, headers);
      if (url.pathname === "/report") return await report(request, env, headers);
      if (url.pathname === "/delete") return await deleteReel(request, env, headers);
      if (url.pathname === "/delete-property-video") {
        return await deletePropertyVideo(request, env, headers);
      }
      if (url.pathname === "/delete-unlinked-video") {
        return await deleteUnlinkedVideo(request, env, headers);
      }
      return json({ error: "not_found" }, 404, headers);
    } catch (error) {
      const status = error.status || 500;
      if (status >= 500) {
        console.error("STAGING_WORKER_500:", error?.message || String(error));
      }
      const code = status === 500 ? "internal_error" : error.message;
      return json({ error: code }, status, headers);
    }
  },
};

async function loadStagingReelSettings(env, token) {
  const defaults = {
    uploadsEnabled: true,
    adminMaxMb: LIMITS.adminMaxMb,
    propertyMaxMb: LIMITS.propertyMaxMb,
    minSizeBytes: LIMITS.minVideoBytes,
    maxDurationSeconds: LIMITS.defaultMaxDurationSeconds,
    allowedExtensions: new Set(ALLOWED_EXTENSIONS),
  };
  try {
    const doc = await firestoreGet("settings/reels", env, token);
    const f = doc?.fields;
    if (!f) return defaults;

    const uploadsEnabled = f.uploadsEnabled ? f.uploadsEnabled.booleanValue !== false : true;
    const rawAdminMb = readFirestoreInt(f.adminMaxSizeMb ?? f.maxVideoSizeMb);
    const rawPropMb = readFirestoreInt(f.propertyMaxSizeMb);
    const rawMinKb = readFirestoreInt(f.minSizeKb);
    const rawMaxDuration = readFirestoreInt(f.maxDurationSeconds);

    const adminMaxMb =
      rawAdminMb != null ? Math.max(1, Math.min(LIMITS.adminMaxMb, rawAdminMb)) : LIMITS.adminMaxMb;
    const propertyMaxMb =
      rawPropMb != null ? Math.max(1, Math.min(LIMITS.propertyMaxMb, rawPropMb)) : LIMITS.propertyMaxMb;
    const minSizeBytes =
      rawMinKb != null
        ? Math.max(LIMITS.minVideoBytes, Math.min(1024, rawMinKb) * 1024)
        : LIMITS.minVideoBytes;
    const maxDurationSeconds =
      rawMaxDuration != null
        ? Math.max(
            LIMITS.minDurationSettingSeconds,
            Math.min(LIMITS.maxDurationSettingSeconds, rawMaxDuration),
          )
        : LIMITS.defaultMaxDurationSeconds;

    const extValues = f.allowedExtensions?.arrayValue?.values;
    const allowedExtensions = new Set();
    if (Array.isArray(extValues)) {
      for (const item of extValues) {
        const ext = String(item?.stringValue || "").trim().toLowerCase().replace(/^\.+/, "");
        if (ALLOWED_EXTENSIONS.has(ext)) allowedExtensions.add(ext);
      }
    }

    return {
      uploadsEnabled,
      adminMaxMb,
      propertyMaxMb,
      minSizeBytes,
      maxDurationSeconds,
      allowedExtensions: allowedExtensions.size > 0 ? allowedExtensions : new Set(ALLOWED_EXTENSIONS),
    };
  } catch (_) {
    return defaults;
  }
}

function readFirestoreInt(field) {
  if (!field) return null;
  if (field.integerValue != null) {
    const n = Number(field.integerValue);
    return Number.isFinite(n) ? Math.round(n) : null;
  }
  if (field.doubleValue != null) {
    const n = Number(field.doubleValue);
    return Number.isFinite(n) ? Math.round(n) : null;
  }
  return null;
}

async function upload(request, env, url, headers) {
  const user = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(user.uid, env, token);

  const scopeParam = (url.searchParams.get("scope") || "").trim().toLowerCase();
  const propertyIdParam = (url.searchParams.get("propertyId") || "").trim();
  if (scopeParam && scopeParam !== "reel" && scopeParam !== "property") {
    throw httpError(400, "invalid_upload_scope");
  }
  if (scopeParam === "reel" && propertyIdParam.length > 0) {
    throw httpError(400, "property_scope_mismatch");
  }
  const isPropertyUpload = scopeParam === "property" || propertyIdParam.length > 0;

  if (!isPropertyUpload && !profile.isAdmin) {
    throw httpError(403, "admin_required");
  }

  let propertyId = null;
  if (isPropertyUpload) {
    propertyId = validDocId(propertyIdParam, "invalid_property_id");
    const propertyDoc = await firestoreGet(`properties/${propertyId}`, env, token);
    if (!propertyDoc) throw httpError(404, "property_not_found");
    if (!profile.isAdmin && !ownsProperty(propertyDoc, user.uid)) {
      throw httpError(403, "property_ownership_required");
    }
  }

  const reelSettings = await loadStagingReelSettings(env, token);
  if (!reelSettings.uploadsEnabled) {
    throw httpError(403, "uploads_disabled");
  }

  const fileName = url.searchParams.get("fileName") || "video.mp4";
  const extension = strictExtension(fileName);
  if (!extension || !reelSettings.allowedExtensions.has(extension)) {
    throw httpError(400, "unsupported_video_type");
  }

  const rawType = (request.headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
  if (!ALLOWED_VIDEO_TYPES.has(rawType)) throw httpError(400, "unsupported_video_type");
  if (EXTENSION_TO_MIME[extension] !== rawType) {
    throw httpError(400, "unsupported_video_type");
  }

  const maxBytes = isPropertyUpload || !profile.isAdmin
    ? reelSettings.propertyMaxMb * 1024 * 1024
    : reelSettings.adminMaxMb * 1024 * 1024;
  const declaredSize = Number(request.headers.get("content-length") || 0);
  if (Number.isFinite(declaredSize) && declaredSize > maxBytes) {
    throw httpError(413, "video_too_large");
  }

  // Atomically reserve daily quota & cooldown slot BEFORE buffering upload payload.
  let quotaReservation = null;
  if (isPropertyUpload && !profile.isAdmin) {
    const initialCharge = Number.isFinite(declaredSize) && declaredSize > 0 ? declaredSize : 0;
    quotaReservation = await reservePropertyUploadQuota(user.uid, initialCharge, env, token);
  }

  let reservedReleased = false;
  try {
    const bytes = await readBoundedBody(request, maxBytes);
    if (bytes.byteLength < LIMITS.minVideoBytes) throw httpError(400, "empty_video");
    if (bytes.byteLength < reelSettings.minSizeBytes) throw httpError(400, "video_too_small");
    if (!isValidVideoSignature(bytes, rawType)) throw httpError(400, "invalid_video_content");

    const durationInfo = parseIsoBmffDurationSeconds(bytes);
    if (!durationInfo) {
      throw httpError(400, "unreadable_video_duration");
    }
    if (durationInfo.effectiveSeconds > reelSettings.maxDurationSeconds) {
      throw httpError(400, "video_duration_exceeded");
    }

    if (quotaReservation && quotaReservation.reservedBytes !== bytes.byteLength) {
      await adjustReservedPropertyUploadBytes(
        quotaReservation,
        bytes.byteLength,
        env,
        token,
      );
      quotaReservation.reservedBytes = bytes.byteLength;
    }

    const uploadId = crypto.randomUUID();
    const key = isPropertyUpload
      ? `properties/${propertyId}/${user.uid}/${Date.now()}-${uploadId}.${extension}`
      : `reels/original/${Date.now()}-${uploadId}.${extension}`;

    await env.REELS_BUCKET.put(key, bytes, {
      httpMetadata: {
        contentType: rawType,
        cacheControl: "public, max-age=31536000, immutable",
      },
      customMetadata: {
        environment: "staging",
        ownerUid: user.uid,
        scope: isPropertyUpload ? "property" : "reel",
        uploadId,
        durationSeconds: durationInfo.effectiveSeconds.toFixed(2),
        ...(propertyId ? { propertyId } : {}),
      },
    });

    const publicUrl = `${env.R2_PUBLIC_BASE_URL.replace(/\/$/, "")}/${key}`;
    const nowMs = Date.now();
    await firestoreSet(
      `pending_video_uploads/${uploadId}`,
      {
        uploadId: stringValue(uploadId),
        key: stringValue(key),
        publicUrl: stringValue(publicUrl),
        uid: stringValue(user.uid),
        scope: stringValue(isPropertyUpload ? "property" : "reel"),
        propertyId: stringValue(propertyId || ""),
        status: stringValue("pending"),
        quotaPath: stringValue(quotaReservation ? quotaReservation.path : ""),
        quotaDay: stringValue(quotaReservation ? quotaReservation.day : ""),
        reservedBytes: integerValue(quotaReservation ? quotaReservation.reservedBytes : 0),
        quotaReleased: { booleanValue: false },
        createdAtMs: integerValue(nowMs),
        expiresAtMs: integerValue(nowMs + PENDING_UPLOAD_TTL_MS),
        createdAt: timestampValue(new Date(nowMs)),
        expiresAt: timestampValue(new Date(nowMs + PENDING_UPLOAD_TTL_MS)),
      },
      env,
      token,
    );

    reservedReleased = true; // Committed upload succeeded
    return json(
      {
        publicUrl,
        key,
        uploadId,
        durationSeconds: Number(durationInfo.effectiveSeconds.toFixed(2)),
        environment: "staging",
        scope: isPropertyUpload ? "property" : "reel",
        ...(propertyId ? { propertyId } : {}),
        bytes: bytes.byteLength,
      },
      201,
      headers,
    );
  } catch (err) {
    if (quotaReservation && !reservedReleased) {
      await releasePropertyUploadQuota(quotaReservation, env, token).catch(() => {});
    }
    throw err;
  }
}

async function deletePropertyVideo(request, env, headers) {
  const user = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(user.uid, env, token);

  const body = await parseJsonBody(request);
  const propertyId = validDocId(body.propertyId, "invalid_property_id");
  const propertyDoc = await firestoreGet(`properties/${propertyId}`, env, token);
  if (propertyDoc && !profile.isAdmin && !ownsProperty(propertyDoc, user.uid)) {
    throw httpError(403, "property_ownership_required");
  }

  let key = null;
  if (typeof body.key === "string" && body.key.trim()) {
    key = body.key.trim().replace(/^\/+/, "");
  } else if (typeof body.videoUrl === "string" && body.videoUrl.trim()) {
    key = r2Key(body.videoUrl.trim(), env);
  }
  if (!key || key.includes("..") || !key.startsWith(`properties/${propertyId}/`)) {
    throw httpError(403, "forbidden_video_key");
  }
  if (!profile.isAdmin && !key.startsWith(`properties/${propertyId}/${user.uid}/`)) {
    throw httpError(403, "forbidden_video_key");
  }

  const targetUrl = `${env.R2_PUBLIC_BASE_URL.replace(/\/$/, "")}/${key}`;
  const matchingProperties = await firestoreQuery("properties", "videoUrl", targetUrl, env, token);
  if (matchingProperties.length > 0) {
    return json({ ok: true, deletedObjects: 0, retained: true }, 200, headers);
  }
  const matchingReels = await findReelsReferencingUrl(targetUrl, env, token);
  const syncedReelSuffix = `/reels/property_${propertyId}`;
  const referencedByOtherReel = matchingReels.some(
    (doc) => !String(doc?.name || "").endsWith(syncedReelSuffix),
  );
  if (referencedByOtherReel) {
    return json({ ok: true, deletedObjects: 0, retained: true }, 200, headers);
  }

  await env.REELS_BUCKET.delete([key]);
  return json({ ok: true, deletedObjects: 1 }, 200, headers);
}

/**
 * Marks a pending R2 upload session as linked after Firestore persistence succeeds.
 * Atomic & idempotent: deletes `pending_video_uploads/{uploadId}` using a
 * Firestore transaction with `exists: true` precondition so duplicate/concurrent
 * confirm calls never double-fail or leave orphan session records.
 */
async function confirmUpload(request, env, headers) {
  const user = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(user.uid, env, token);
  const body = await parseJsonBody(request);
  const uploadId = validDocId(body.uploadId, "invalid_upload_id");
  const pendingPath = `pending_video_uploads/${uploadId}`;
  const pendingDoc = await firestoreGet(pendingPath, env, token);
  if (!pendingDoc) {
    return json({ ok: true, confirmed: true, alreadyConfirmed: true }, 200, headers);
  }
  const f = pendingDoc.fields || {};
  const ownerUid = f.uid?.stringValue || "";
  if (!profile.isAdmin && ownerUid !== user.uid) {
    throw httpError(403, "property_ownership_required");
  }
  if (f.status?.stringValue && f.status.stringValue !== "pending") {
    return json({ ok: true, confirmed: false, alreadyCancelled: true }, 200, headers);
  }
  const publicUrl = f.publicUrl?.stringValue || "";
  const isLinked = publicUrl ? await isUrlLinkedInFirestore(publicUrl, null, env, token) : false;
  if (!isLinked) {
    return json({ ok: false, confirmed: false, pending: true }, 200, headers);
  }
  const fullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${pendingPath}`;
  const confirmedNow = await runFirestoreTx(env, token, async (tx) => {
    const fresh = await firestoreGet(pendingPath, env, token, tx);
    if (!fresh) return { result: false, writes: [] };
    return {
      result: true,
      writes: [
        {
          delete: fullName,
          currentDocument: { exists: true },
        },
      ],
    };
  });
  return json(
    confirmedNow
      ? { ok: true, confirmed: true, uploadId }
      : { ok: true, confirmed: true, alreadyConfirmed: true },
    200,
    headers,
  );
}

/**
 * Bounded, auditable orphan R2 cleanup on Staging only.
 * Only deletes objects whose pending upload session expired (>= 15 min) AND
 * that are not referenced by any `properties` or `reels` document.
 */
async function cleanupOrphans(request, env, headers) {
  assertStagingEnvironment(env);
  const user = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(user.uid, env, token);
  if (!profile.isAdmin) throw httpError(403, "admin_required");

  let body = {};
  try {
    body = await parseJsonBody(request);
  } catch (_) {}
  const requestedLimit = Number(body.limit || CLEANUP_ORPHANS_BATCH_LIMIT);
  const batchLimit = Number.isFinite(requestedLimit)
    ? Math.max(1, Math.min(CLEANUP_ORPHANS_BATCH_LIMIT, Math.trunc(requestedLimit)))
    : CLEANUP_ORPHANS_BATCH_LIMIT;

  const pendingDocs = await firestoreQuery("pending_video_uploads", "status", "pending", env, token);
  const nowMs = Date.now();
  let scanned = 0;
  let deleted = 0;
  let retained = 0;
  let activeSkipped = 0;
  let errors = 0;

  for (const doc of pendingDocs) {
    if (scanned >= batchLimit) break;
    const f = doc.fields || {};
    const expiresAtMs = Number(f.expiresAtMs?.integerValue || 0);
    if (expiresAtMs > nowMs) {
      activeSkipped++;
      continue;
    }
    scanned++;
    const uploadId = f.uploadId?.stringValue || doc.name.split("/").pop();
    const key = f.key?.stringValue || "";
    const publicUrl = f.publicUrl?.stringValue || "";
    try {
      const linked = publicUrl ? await isUrlLinkedInFirestore(publicUrl, null, env, token) : false;
      if (linked) {
        retained++;
        await firestoreDelete(`pending_video_uploads/${uploadId}`, env, token);
        continue;
      }
      if (key && !key.includes("..") && (key.startsWith("properties/") || key.startsWith("reels/"))) {
        await env.REELS_BUCKET.delete([key]);
        deleted++;
      }
      await firestoreDelete(`pending_video_uploads/${uploadId}`, env, token);
    } catch (_) {
      errors++;
    }
  }

  return json({ ok: true, scanned, deleted, retained, activeSkipped, errors }, 200, headers);
}

/**
 * Deletes a newly uploaded unlinked R2 video object when saving its Firestore
 * document fails or is cancelled, and atomically/idempotently refunds the
 * exact daily upload quota reserved for THAT specific upload session.
 */
async function deleteUnlinkedVideo(request, env, headers) {
  const user = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(user.uid, env, token);

  const body = await parseJsonBody(request);
  let key = null;
  if (typeof body.videoUrl === "string" && body.videoUrl.trim()) {
    key = r2Key(body.videoUrl.trim(), env);
  } else if (typeof body.key === "string" && body.key.trim()) {
    const candidate = body.key.trim().replace(/^\/+/, "");
    if (!candidate.includes("..") && (candidate.startsWith("reels/") || candidate.startsWith("properties/"))) {
      key = candidate;
    }
  }
  if (!key) throw httpError(400, "invalid_video_key");

  const targetUrl = `${env.R2_PUBLIC_BASE_URL.replace(/\/$/, "")}/${key}`;
  let expectedPropertyId = "";

  if (key.startsWith("reels/")) {
    if (!profile.isAdmin) throw httpError(403, "admin_required");
    if (await isUrlLinkedInFirestore(targetUrl, null, env, token)) {
      return json({ ok: true, deletedObjects: 0, retained: true, quotaRefunded: false }, 200, headers);
    }
    await env.REELS_BUCKET.delete([key]);
  } else if (key.startsWith("properties/")) {
    const parts = key.split("/");
    const propertyId = validDocId(parts[1] || "", "invalid_property_id");
    expectedPropertyId = propertyId;
    const bodyPropId = typeof body.propertyId === "string" ? body.propertyId.trim() : "";
    if (bodyPropId && bodyPropId !== propertyId) {
      throw httpError(403, "property_ownership_required");
    }
    const ownerUidInKey = parts[2] || "";
    const propertyDoc = await firestoreGet(`properties/${propertyId}`, env, token);
    if (!profile.isAdmin) {
      if ((propertyDoc && !ownsProperty(propertyDoc, user.uid)) || ownerUidInKey !== user.uid) {
        throw httpError(403, "property_ownership_required");
      }
    }
    if (propertyDoc?.fields?.videoUrl?.stringValue === targetUrl) {
      return json({ ok: true, deletedObjects: 0, retained: true, quotaRefunded: false }, 200, headers);
    }
    if (await isUrlLinkedInFirestore(targetUrl, null, env, token)) {
      return json({ ok: true, deletedObjects: 0, retained: true, quotaRefunded: false }, 200, headers);
    }
    await env.REELS_BUCKET.delete([key]);
  } else {
    throw httpError(403, "forbidden_video_key");
  }

  let candidateUploadId = typeof body.uploadId === "string" ? body.uploadId.trim() : "";
  if (candidateUploadId && !/^[A-Za-z0-9_-]{1,128}$/.test(candidateUploadId)) {
    throw httpError(400, "invalid_upload_id");
  }
  if (!candidateUploadId) {
    const matches = await firestoreQuery("pending_video_uploads", "publicUrl", targetUrl, env, token);
    if (matches.length > 0) {
      candidateUploadId = String(matches[0].name || "").split("/").pop() || "";
    }
  }

  let quotaRefunded = false;
  if (candidateUploadId) {
    const pendingPath = `pending_video_uploads/${candidateUploadId}`;
    const pendingFullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${pendingPath}`;
    quotaRefunded = await runFirestoreTx(env, token, async (tx) => {
      const pendingDoc = await firestoreGet(pendingPath, env, token, tx);
      if (!pendingDoc) return { result: false, writes: [] };
      const pf = pendingDoc.fields || {};
      const pUid = pf.uid?.stringValue || "";
      const pKey = pf.key?.stringValue || "";
      const pStatus = pf.status?.stringValue || "pending";
      const pReleased = pf.quotaReleased?.booleanValue === true;
      const pPropId = pf.propertyId?.stringValue || "";
      if (
        (!profile.isAdmin && pUid !== user.uid) ||
        pKey !== key ||
        (expectedPropertyId && pPropId && pPropId !== expectedPropertyId) ||
        pStatus !== "pending" ||
        pReleased
      ) {
        return { result: false, writes: [] };
      }

      const writes = [
        {
          delete: pendingFullName,
          currentDocument: { exists: true },
        },
      ];
      let refunded = false;
      const qPath = pf.quotaPath?.stringValue || "";
      const reservedBytes = Number(pf.reservedBytes?.integerValue || 0);
      if (qPath && pUid) {
        const qDoc = await firestoreGet(qPath, env, token, tx);
        if (qDoc) {
          const qf = qDoc.fields || {};
          const prevCount = Number(qf.count?.integerValue || 0);
          const prevBytes = Number(qf.bytes?.integerValue || 0);
          const qFullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${qPath}`;
          const nowMs = Date.now();
          writes.push({
            update: {
              name: qFullName,
              fields: {
                uid: stringValue(qf.uid?.stringValue || pUid),
                day: stringValue(qf.day?.stringValue || pf.quotaDay?.stringValue || ""),
                count: integerValue(Math.max(0, prevCount - 1)),
                bytes: integerValue(Math.max(0, prevBytes - reservedBytes)),
                // Keep lastUploadMs intact so rapid upload+cancel cannot bypass cooldown.
                lastUploadMs: integerValue(Number(qf.lastUploadMs?.integerValue || 0)),
                updatedAt: timestampValue(new Date(nowMs)),
              },
            },
            currentDocument: { exists: true },
          });
          refunded = prevCount > 0;
        }
      }
      return { result: refunded, writes };
    });
  }

  return json({ ok: true, deletedObjects: 1, quotaRefunded }, 200, headers);
}

async function recordEvent(request, env, headers) {
  const body = await parseJsonBody(request);
  const reelId = validId(body.reelId);
  const event = typeof body.event === "string" ? body.event.trim() : "";
  if (!Object.prototype.hasOwnProperty.call(counters, event)) throw httpError(400, "invalid_event");
  const token = await googleAccessToken(env);
  const ip = request.headers.get("cf-connecting-ip") || "guest";
  const windowMs = EVENT_DEDUP_WINDOWS_MS[event] || 60000;
  const dedupeId = await sha256(`${ip}:${reelId}:${event}:${Math.floor(Date.now() / windowMs)}`);
  const dedupPath = `reel_event_dedup/${dedupeId}`;
  const dedupFull = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${dedupPath}`;
  const reelPath = `reels/${reelId}`;
  const reelFull = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${reelPath}`;
  const now = new Date();

  const result = await runFirestoreTx(env, token, async (tx) => {
    const [dedupDoc, reelDoc] = await Promise.all([
      firestoreGet(dedupPath, env, token, tx),
      firestoreGet(reelPath, env, token, tx),
    ]);
    if (!reelDoc) throw httpError(404, "reel_not_found");
    if (dedupDoc) return { result: { ok: true, duplicate: true }, writes: [] };
    return {
      result: { ok: true },
      writes: [
        {
          update: {
            name: dedupFull,
            fields: {
              reelId: stringValue(reelId),
              event: stringValue(event),
              createdAt: timestampValue(now),
              expiresAt: timestampValue(new Date(now.getTime() + 86400000)),
            },
          },
          currentDocument: { exists: false },
        },
        {
          update: { name: reelFull },
          updateMask: { fieldPaths: [] },
          updateTransforms: [
            { fieldPath: counters[event], increment: { integerValue: "1" } },
            { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
          ],
          currentDocument: { exists: true },
        },
      ],
    };
  });
  return json(result, 200, headers);
}

async function interaction(request, env, headers) {
  const user = await authenticatedUser(request, env);
  const body = await parseJsonBody(request);
  const reelId = validId(body.reelId);
  const type = body.type === "like" ? "like" : body.type === "save" ? "save" : null;
  if (!type) throw httpError(400, "invalid_interaction");
  const collection = type === "like" ? "reel_likes" : "reel_saves";
  const counter = type === "like" ? "likes" : "saves";
  const path = `${collection}/${user.uid}_${reelId}`;
  const docFullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${path}`;
  const reelFullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/reels/${reelId}`;
  const token = await googleAccessToken(env);
  await getActiveUserProfile(user.uid, env, token);

  const result = await runFirestoreTx(env, token, async (txId) => {
    const [reelDoc, interactionDoc] = await Promise.all([
      firestoreGet(`reels/${reelId}`, env, token, txId),
      firestoreGet(path, env, token, txId),
    ]);
    if (!reelDoc) throw httpError(404, "reel_not_found");
    const exists = Boolean(interactionDoc);
    const parsedCounter = parseNonNegativeCounter(reelDoc.fields?.[counter]);
    const baseCount = parsedCounter.valid
      ? parsedCounter.value
      : await firestoreCountByFieldInTx(collection, "reelId", reelId, env, token, txId);
    const nextCount = exists ? Math.max(0, baseCount - 1) : baseCount + 1;
    const now = new Date();
    const writes = [];
    if (exists) {
      writes.push({
        delete: docFullName,
        currentDocument: { exists: true },
      });
    } else {
      writes.push({
        update: {
          name: docFullName,
          fields: {
            userId: stringValue(user.uid),
            reelId: stringValue(reelId),
            createdAt: timestampValue(now),
          },
        },
        currentDocument: { exists: false },
      });
    }
    writes.push({
      update: {
        name: reelFullName,
        fields: {
          [counter]: integerValue(nextCount),
          updatedAt: timestampValue(now),
        },
      },
      updateMask: { fieldPaths: [counter, "updatedAt"] },
      currentDocument: { exists: true },
    });
    return { result: { active: !exists }, writes };
  });
  return json(result, 200, headers);
}

async function report(request, env, headers) {
  const user = await authenticatedUser(request, env);
  const body = await parseJsonBody(request);
  const reelId = validId(body.reelId);
  const path = `reel_reports/${user.uid}_${reelId}`;
  const token = await googleAccessToken(env);
  await getActiveUserProfile(user.uid, env, token);
  if (!(await firestoreExists(`reels/${reelId}`, env, token))) throw httpError(404, "reel_not_found");
  if (await firestoreExists(path, env, token)) {
    return json({ ok: true, duplicate: true }, 200, headers);
  }
  const reelTitle = typeof body.reelTitle === "string" ? body.reelTitle.trim().slice(0, 200) : "";
  const thumbnailUrl =
    typeof body.thumbnailUrl === "string" ? body.thumbnailUrl.trim().slice(0, 1000) : "";
  const reasonRaw = typeof body.reason === "string" ? body.reason.trim() : "";
  const reason = (reasonRaw || "سبب آخر").slice(0, 100);
  const details = typeof body.details === "string" ? body.details.trim().slice(0, 1000) : "";
  await firestoreSet(
    path,
    {
      userId: stringValue(user.uid),
      reelId: stringValue(reelId),
      reelTitle: stringValue(reelTitle),
      thumbnailUrl: stringValue(thumbnailUrl),
      reason: stringValue(reason),
      details: stringValue(details),
      status: stringValue("open"),
      createdAt: timestampValue(new Date()),
    },
    env,
    token,
  );
  await incrementReel(reelId, "reports", 1, env, token);
  return json({ ok: true }, 201, headers);
}

async function deleteReel(request, env, headers) {
  const user = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(user.uid, env, token);
  if (!profile.isAdmin) throw httpError(403, "admin_required");

  const body = await parseJsonBody(request);
  const reelId = validId(body.reelId);
  const reel = await firestoreGet(`reels/${reelId}`, env, token);
  if (!reel) throw httpError(404, "reel_not_found");

  const reelUrls = urlsFromReel(reel);
  const uniqueUrls = [...new Set(reelUrls)];
  const keys = [];
  for (const url of uniqueUrls) {
    if (await isUrlLinkedInFirestore(url, reelId, env, token)) continue;
    const key = r2Key(url, env);
    if (key) keys.push(key);
  }
  if (keys.length) await env.REELS_BUCKET.delete(keys);

  for (const collection of ["reel_likes", "reel_saves", "reel_reports", "reel_event_dedup"]) {
    const documents = await firestoreQuery(collection, "reelId", reelId, env, token);
    await Promise.all(
      documents.map((document) => {
        const marker = `/documents/`;
        return firestoreDelete(document.name.split(marker)[1], env, token);
      }),
    );
  }
  await firestoreDelete(`reels/${reelId}`, env, token);
  return json({ ok: true, deletedObjects: keys.length }, 200, headers);
}

/**
 * Verifies a Firebase ID Token strictly for the Staging Firebase project:
 * 1) Decodes & validates JWT claims (`alg=RS256`, `aud`, `iss`, `sub`, `exp`, `iat`, `auth_time`, non-anonymous)
 * 2) Cryptographically verifies RS256 signature against Google's JWK public keys
 * 3) Confirms active non-disabled/non-revoked user account via Identity Toolkit accounts:lookup
 */
export async function verifyFirebaseJwt(idToken, env) {
  const parts = String(idToken || "").split(".");
  if (parts.length !== 3 || parts.some((p) => !p)) {
    throw httpError(401, "invalid_token");
  }
  let header;
  let claims;
  try {
    header = JSON.parse(decodeBase64UrlToString(parts[0]));
    claims = JSON.parse(decodeBase64UrlToString(parts[1]));
  } catch (_) {
    throw httpError(401, "invalid_token");
  }

  if (header?.alg !== "RS256" || typeof header?.kid !== "string" || !header.kid.trim()) {
    throw httpError(401, "invalid_token");
  }

  const expectedProjectId = env.FIREBASE_PROJECT_ID;
  if (!expectedProjectId || claims?.aud !== expectedProjectId) {
    throw httpError(401, "invalid_token");
  }
  if (claims?.iss !== `https://securetoken.google.com/${expectedProjectId}`) {
    throw httpError(401, "invalid_token");
  }
  if (typeof claims?.sub !== "string" || claims.sub.trim().length === 0 || claims.sub.length > 128) {
    throw httpError(401, "invalid_token");
  }

  const nowSeconds = Math.floor(Date.now() / 1000);
  if (!Number.isFinite(claims?.exp) || claims.exp <= nowSeconds) {
    throw httpError(401, "token_expired");
  }
  if (!Number.isFinite(claims?.iat) || claims.iat > nowSeconds + 300) {
    throw httpError(401, "invalid_token");
  }
  if (claims?.auth_time != null && (!Number.isFinite(claims.auth_time) || claims.auth_time > nowSeconds + 300)) {
    throw httpError(401, "invalid_token");
  }
  if (claims?.firebase?.sign_in_provider === "anonymous") {
    throw httpError(403, "registered_account_required");
  }

  let jwk = await getGoogleJwk(header.kid, false);
  if (!jwk) {
    jwk = await getGoogleJwk(header.kid, true);
  }
  if (!jwk || jwk.kty !== "RSA") {
    throw httpError(401, "invalid_token");
  }

  let cryptoKey;
  try {
    cryptoKey = await crypto.subtle.importKey(
      "jwk",
      jwk,
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["verify"],
    );
  } catch (_) {
    throw httpError(401, "invalid_token");
  }

  const signingInput = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
  let signature;
  try {
    signature = decodeBase64UrlToBytes(parts[2]);
  } catch (_) {
    throw httpError(401, "invalid_token");
  }

  const validSig = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    cryptoKey,
    signature,
    signingInput,
  );
  if (!validSig) {
    throw httpError(401, "invalid_token");
  }
  return claims;
}

async function getGoogleJwk(kid, forceRefresh) {
  const now = Date.now();
  if (!forceRefresh && cachedJwks && cachedJwks.expiresAt > now) {
    return cachedJwks.keysByKid.get(kid) || null;
  }
  if (forceRefresh && cachedJwks && now - lastForcedJwksFetchAt < 60000) {
    return cachedJwks.keysByKid.get(kid) || null;
  }
  if (forceRefresh) {
    lastForcedJwksFetchAt = now;
  }
  const res = await fetch(GOOGLE_JWK_URL);
  if (!res.ok) throw httpError(503, "auth_keys_unavailable");
  const body = await res.json();
  const keysByKid = new Map();
  for (const key of body?.keys || []) {
    if (key?.kid) keysByKid.set(key.kid, key);
  }
  const cacheHeader = res.headers.get("cache-control") || "";
  const maxAgeMatch = /max-age=(\d+)/i.exec(cacheHeader);
  const ttlSeconds = maxAgeMatch ? Math.max(60, Math.min(86400, Number(maxAgeMatch[1]))) : 3600;
  cachedJwks = { keysByKid, expiresAt: now + ttlSeconds * 1000 };
  return keysByKid.get(kid) || null;
}

async function authenticatedUser(request, env) {
  const authorization = request.headers.get("authorization") || "";
  if (!authorization.startsWith("Bearer ")) throw httpError(401, "authentication_required");
  const idToken = authorization.slice(7).trim();
  if (!idToken) throw httpError(401, "authentication_required");

  const claims = await verifyFirebaseJwt(idToken, env);

  const response = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${env.FIREBASE_WEB_API_KEY}`,
    {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ idToken }),
    },
  );
  if (!response.ok) throw httpError(401, "invalid_token");
  const payload = await response.json();
  const account = payload.users?.[0];
  const uid = account?.localId;
  if (!uid || uid !== claims.sub) throw httpError(401, "invalid_token");
  if (account.disabled === true) throw httpError(403, "account_disabled");
  const hasProvider = Array.isArray(account.providerUserInfo) && account.providerUserInfo.length > 0;
  const hasEmailOrPhone = Boolean(account.email || account.phoneNumber);
  if (!hasProvider && !hasEmailOrPhone) throw httpError(403, "registered_account_required");
  return { uid };
}

async function getActiveUserProfile(uid, env, token) {
  const response = await firestoreGet(`users/${uid}`, env, token);
  const fields = response?.fields;
  if (!fields || fields.isBlocked?.booleanValue === true) {
    throw httpError(403, "account_blocked");
  }
  return {
    uid,
    isAdmin: fields.isAdmin?.booleanValue === true,
    isVerified: fields.isVerified?.booleanValue === true,
    fields,
  };
}

function ownsProperty(propertyDoc, uid) {
  const fields = propertyDoc?.fields || {};
  const userId = fields.userId?.stringValue || "";
  const publisherUid = fields.publisherUid?.stringValue || "";
  if (!userId && !publisherUid) return false;
  if (userId && userId !== uid) return false;
  if (publisherUid && publisherUid !== uid) return false;
  return userId === uid || publisherUid === uid;
}

async function findReelsReferencingUrl(targetUrl, env, token) {
  const [byVideo, byThumb, byAuto] = await Promise.all([
    firestoreQuery("reels", "videoUrl", targetUrl, env, token),
    firestoreQuery("reels", "thumbnailUrl", targetUrl, env, token),
    firestoreQuery("reels", "qualityUrls.auto", targetUrl, env, token),
  ]);
  const deduped = new Map();
  for (const doc of [...byVideo, ...byThumb, ...byAuto]) {
    if (doc?.name) deduped.set(doc.name, doc);
  }
  return [...deduped.values()];
}

async function isUrlLinkedInFirestore(targetUrl, excludedReelId, env, token) {
  const matchingProperties = await firestoreQuery("properties", "videoUrl", targetUrl, env, token);
  if (matchingProperties.length > 0) return true;
  const matchingReels = await findReelsReferencingUrl(targetUrl, env, token);
  return matchingReels.some(
    (doc) => !excludedReelId || !String(doc?.name || "").endsWith(`/reels/${excludedReelId}`),
  );
}

async function txBackoff(attempt) {
  const ms = Math.min(200, 12 * (attempt + 1)) + Math.floor(Math.random() * 20);
  await new Promise((resolve) => setTimeout(resolve, ms));
}

async function runFirestoreTx(env, token, handler) {
  const maxAttempts = 10;
  for (let attempt = 0; attempt < maxAttempts; attempt++) {
    const beginRes = await fetch(`${firestoreBase(env)}:beginTransaction`, {
      method: "POST",
      headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
      body: JSON.stringify({ options: { readWrite: {} } }),
    });
    if (!beginRes.ok) throw new Error("firestore_begin_tx_failed");
    const { transaction } = await beginRes.json();
    try {
      const { result, writes } = await handler(transaction);
      if (!writes || writes.length === 0) {
        await fetch(`${firestoreBase(env)}:rollback`, {
          method: "POST",
          headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
          body: JSON.stringify({ transaction }),
        }).catch(() => {});
        return result;
      }
      const commitRes = await fetch(`${firestoreBase(env)}:commit`, {
        method: "POST",
        headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
        body: JSON.stringify({ transaction, writes }),
      });
      if (commitRes.status === 409) {
        if (attempt + 1 < maxAttempts) await txBackoff(attempt);
        continue;
      }
      if (!commitRes.ok) {
        const body = await commitRes.text().catch(() => "");
        if (
          commitRes.status === 400 &&
          (body.includes("ABORTED") || body.includes("FAILED_PRECONDITION"))
        ) {
          if (attempt + 1 < maxAttempts) await txBackoff(attempt);
          continue;
        }
        await fetch(`${firestoreBase(env)}:rollback`, {
          method: "POST",
          headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
          body: JSON.stringify({ transaction }),
        }).catch(() => {});
        throw new Error("firestore_commit_tx_failed");
      }
      return result;
    } catch (err) {
      await fetch(`${firestoreBase(env)}:rollback`, {
        method: "POST",
        headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
        body: JSON.stringify({ transaction }),
      }).catch(() => {});
      if (err?.retryableTx) {
        if (attempt + 1 < maxAttempts) await txBackoff(attempt);
        continue;
      }
      throw err;
    }
  }
  throw httpError(409, "transaction_contention");
}

async function reservePropertyUploadQuota(uid, incomingBytes, env, token) {
  const day = new Date().toISOString().slice(0, 10);
  const path = `property_video_upload_limits/${uid}_${day}`;
  const fullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${path}`;
  return await runFirestoreTx(env, token, async (tx) => {
    const doc = await firestoreGet(path, env, token, tx);
    const fields = doc?.fields || {};
    const count = Number(fields.count?.integerValue || 0);
    const bytes = Number(fields.bytes?.integerValue || 0);
    const lastUploadMs = Number(fields.lastUploadMs?.integerValue || 0);
    const now = Date.now();

    if (lastUploadMs > 0 && now - lastUploadMs < LIMITS.propertyCooldownMs) {
      throw httpError(429, "upload_rate_limited");
    }
    if (count >= LIMITS.propertyDailyMaxCount) {
      throw httpError(429, "daily_upload_quota_exceeded");
    }
    if (bytes + incomingBytes > LIMITS.propertyDailyMaxBytes) {
      throw httpError(429, "daily_upload_quota_exceeded");
    }

    const newCount = count + 1;
    const newBytes = bytes + incomingBytes;
    return {
      result: { path, fullName, uid, day, reservedBytes: incomingBytes },
      writes: [
        {
          update: {
            name: fullName,
            fields: {
              uid: stringValue(uid),
              day: stringValue(day),
              count: integerValue(newCount),
              bytes: integerValue(newBytes),
              lastUploadMs: integerValue(now),
              updatedAt: timestampValue(new Date(now)),
            },
          },
        },
      ],
    };
  });
}

async function adjustReservedPropertyUploadBytes(reservation, actualBytes, env, token) {
  const delta = actualBytes - reservation.reservedBytes;
  if (delta === 0) return;
  await runFirestoreTx(env, token, async (tx) => {
    const doc = await firestoreGet(reservation.path, env, token, tx);
    const fields = doc?.fields || {};
    const count = Number(fields.count?.integerValue || 1);
    const currentBytes = Number(fields.bytes?.integerValue || 0);
    const nextBytes = Math.max(0, currentBytes + delta);
    if (delta > 0 && nextBytes > LIMITS.propertyDailyMaxBytes) {
      throw httpError(429, "daily_upload_quota_exceeded");
    }
    const now = Date.now();
    return {
      result: true,
      writes: [
        {
          update: {
            name: reservation.fullName,
            fields: {
              uid: stringValue(reservation.uid),
              day: stringValue(reservation.day),
              count: integerValue(count),
              bytes: integerValue(nextBytes),
              lastUploadMs: integerValue(Number(fields.lastUploadMs?.integerValue || now)),
              updatedAt: timestampValue(new Date(now)),
            },
          },
        },
      ],
    };
  });
}

async function releasePropertyUploadQuota(reservation, env, token) {
  await runFirestoreTx(env, token, async (tx) => {
    const doc = await firestoreGet(reservation.path, env, token, tx);
    if (!doc) return { result: false, writes: [] };
    const fields = doc.fields || {};
    const count = Math.max(0, Number(fields.count?.integerValue || 0) - 1);
    const bytes = Math.max(0, Number(fields.bytes?.integerValue || 0) - reservation.reservedBytes);
    const now = Date.now();
    return {
      result: true,
      writes: [
        {
          update: {
            name: reservation.fullName,
            fields: {
              uid: stringValue(reservation.uid),
              day: stringValue(reservation.day),
              count: integerValue(count),
              bytes: integerValue(bytes),
              lastUploadMs: integerValue(count > 0 ? Number(fields.lastUploadMs?.integerValue || 0) : 0),
              updatedAt: timestampValue(new Date(now)),
            },
          },
        },
      ],
    };
  });
}

function readU32(bytes, off) {
  return (
    ((bytes[off] << 24) >>> 0) +
    (bytes[off + 1] << 16) +
    (bytes[off + 2] << 8) +
    bytes[off + 3]
  );
}

function readU64(bytes, off) {
  const hi = readU32(bytes, off);
  const lo = readU32(bytes, off + 4);
  return hi * 4294967296 + lo;
}

function boxType(bytes, off) {
  return String.fromCharCode(bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]);
}

function walkBoxes(bytes, start, end, visitor) {
  let offset = start;
  while (offset + 8 <= end) {
    let size = readU32(bytes, offset);
    const type = boxType(bytes, offset + 4);
    let headerSize = 8;
    if (size === 1) {
      if (offset + 16 > end) break;
      size = readU64(bytes, offset + 8);
      headerSize = 16;
    } else if (size === 0) {
      size = end - offset;
    }
    if (!Number.isFinite(size) || size < headerSize || offset + size > end) break;
    visitor(type, offset + headerSize, offset + size);
    offset += size;
  }
}

/**
 * Parses ISO BMFF (`MP4`/`MOV`/`M4V`) container boxes (`moov -> mvhd`, `trak -> tkhd`, `mdia -> mdhd`)
 * to determine true media duration without relying on client-supplied metadata.
 */
export function parseIsoBmffDurationSeconds(bytes) {
  if (!(bytes instanceof Uint8Array) || bytes.byteLength < 16) return null;
  let mvhdTimescale = 0;
  let mvhdSeconds = null;
  let maxTrackSeconds = 0;

  walkBoxes(bytes, 0, bytes.byteLength, (topType, mStart, mEnd) => {
    if (topType !== "moov") return;
    const rawTkhdDurations = [];
    walkBoxes(bytes, mStart, mEnd, (childType, cStart, cEnd) => {
      if (childType === "mvhd" && cStart + 4 <= cEnd) {
        const version = bytes[cStart];
        if (version === 0 && cStart + 20 <= cEnd) {
          const ts = readU32(bytes, cStart + 12);
          const dur = readU32(bytes, cStart + 16);
          if (ts > 0 && dur > 0) {
            mvhdTimescale = ts;
            mvhdSeconds = dur / ts;
          }
        } else if (version === 1 && cStart + 32 <= cEnd) {
          const ts = readU32(bytes, cStart + 20);
          const dur = readU64(bytes, cStart + 24);
          if (ts > 0 && dur > 0) {
            mvhdTimescale = ts;
            mvhdSeconds = dur / ts;
          }
        }
      } else if (childType === "trak") {
        walkBoxes(bytes, cStart, cEnd, (tType, tStart, tEnd) => {
          if (tType === "tkhd" && tStart + 4 <= tEnd) {
            const version = bytes[tStart];
            if (version === 0 && tStart + 24 <= tEnd) {
              rawTkhdDurations.push(readU32(bytes, tStart + 20));
            } else if (version === 1 && tStart + 36 <= tEnd) {
              rawTkhdDurations.push(readU64(bytes, tStart + 28));
            }
          } else if (tType === "mdia") {
            walkBoxes(bytes, tStart, tEnd, (mdType, mdStart, mdEnd) => {
              if (mdType !== "mdhd" || mdStart + 4 > mdEnd) return;
              const version = bytes[mdStart];
              if (version === 0 && mdStart + 20 <= mdEnd) {
                const ts = readU32(bytes, mdStart + 12);
                const dur = readU32(bytes, mdStart + 16);
                if (ts > 0 && dur > 0) {
                  maxTrackSeconds = Math.max(maxTrackSeconds, dur / ts);
                }
              } else if (version === 1 && mdStart + 32 <= mdEnd) {
                const ts = readU32(bytes, mdStart + 20);
                const dur = readU64(bytes, mdStart + 24);
                if (ts > 0 && dur > 0) {
                  maxTrackSeconds = Math.max(maxTrackSeconds, dur / ts);
                }
              }
            });
          }
        });
      }
    });
    if (mvhdTimescale > 0) {
      for (const tkDur of rawTkhdDurations) {
        if (tkDur > 0) {
          maxTrackSeconds = Math.max(maxTrackSeconds, tkDur / mvhdTimescale);
        }
      }
    }
  });

  if (mvhdSeconds == null || !Number.isFinite(mvhdSeconds) || mvhdSeconds <= 0) {
    return null;
  }
  const effectiveSeconds = Math.max(mvhdSeconds, maxTrackSeconds);
  return Number.isFinite(effectiveSeconds) && effectiveSeconds > 0
    ? { mvhdSeconds, maxTrackSeconds, effectiveSeconds }
    : null;
}

async function readBoundedBody(request, maxBytes) {
  if (!request.body) return new Uint8Array(0);
  const reader = request.body.getReader();
  const chunks = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    const chunk = value instanceof Uint8Array ? value : new Uint8Array(value);
    total += chunk.byteLength;
    if (total > maxBytes) {
      await reader.cancel().catch(() => {});
      throw httpError(413, "video_too_large");
    }
    chunks.push(chunk);
  }
  const merged = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    merged.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return merged;
}

export function isValidVideoSignature(bytes, contentType) {
  if (!(bytes instanceof Uint8Array) || bytes.byteLength < 12) return false;
  // ISO Base Media (MP4 / MOV / M4V): "ftyp" box at offset 4..8
  const isIsoBmff =
    bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70;
  // WebM / Matroska EBML header: 1A 45 DF A3
  const isWebm =
    bytes[0] === 0x1a && bytes[1] === 0x45 && bytes[2] === 0xdf && bytes[3] === 0xa3;
  if (contentType === "video/webm") return isWebm;
  return isIsoBmff;
}

async function googleAccessToken(env) {
  if (cachedGoogleToken?.expiresAt > Date.now() + 60000) return cachedGoogleToken.value;
  if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) throw new Error("missing_service_account");
  const account = JSON.parse(String(env.FIREBASE_SERVICE_ACCOUNT_JSON).replace(/^\uFEFF/, "").trim());
  if (
    account.project_id === FORBIDDEN_PROD_PROJECT_ID ||
    account.project_id !== env.FIREBASE_PROJECT_ID ||
    env.FIREBASE_PROJECT_ID !== STAGING_PROJECT_ID
  ) {
    throw new Error("service_account_project_mismatch");
  }
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = base64Url(
    JSON.stringify({
      iss: account.client_email,
      scope: "https://www.googleapis.com/auth/datastore",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    }),
  );
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemBytes(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(`${header}.${claims}`),
  );
  const assertion = `${header}.${claims}.${base64UrlBytes(new Uint8Array(signature))}`;
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) throw new Error("google_token_failed");
  const payload = await response.json();
  cachedGoogleToken = {
    value: payload.access_token,
    expiresAt: Date.now() + payload.expires_in * 1000,
  };
  return cachedGoogleToken.value;
}

const firestoreBase = (env) =>
  `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

async function firestoreGet(path, env, token, transactionId = null) {
  const suffix = transactionId ? `?transaction=${encodeURIComponent(transactionId)}` : "";
  const r = await fetch(`${firestoreBase(env)}/${path}${suffix}`, {
    headers: { authorization: `Bearer ${token}` },
  });
  if (r.status === 404) return null;
  if (!r.ok) {
    if (transactionId) {
      const body = r.status === 400 ? await r.text().catch(() => "") : "";
      if (r.status === 409 || (r.status === 400 && body.includes("ABORTED"))) {
        const err = httpError(409, "transaction_contention");
        err.retryableTx = true;
        throw err;
      }
    }
    throw new Error("firestore_get_failed");
  }
  return r.json();
}
async function firestoreExists(path, env, token) {
  return (await firestoreGet(path, env, token)) !== null;
}
async function firestoreSet(path, fields, env, token) {
  const r = await fetch(`${firestoreBase(env)}/${path}`, {
    method: "PATCH",
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    body: JSON.stringify({ fields }),
  });
  if (!r.ok) throw new Error("firestore_set_failed");
}
async function firestoreDelete(path, env, token) {
  const r = await fetch(`${firestoreBase(env)}/${path}`, {
    method: "DELETE",
    headers: { authorization: `Bearer ${token}` },
  });
  if (!r.ok && r.status !== 404) throw new Error("firestore_delete_failed");
}
async function firestoreQuery(collection, field, value, env, token) {
  const structuredQuery = { from: [{ collectionId: collection }] };
  if (field) {
    structuredQuery.where = {
      fieldFilter: { field: { fieldPath: field }, op: "EQUAL", value: stringValue(value) },
    };
  }
  const r = await fetch(`${firestoreBase(env)}:runQuery`, {
    method: "POST",
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    body: JSON.stringify({ structuredQuery }),
  });
  if (!r.ok) throw new Error("firestore_query_failed");
  const rows = await r.json();
  return rows.map((row) => row.document).filter(Boolean);
}
function parseNonNegativeCounter(fieldValue) {
  if (!fieldValue || typeof fieldValue !== "object") return { valid: false, value: 0 };
  if (fieldValue.integerValue == null) return { valid: false, value: 0 };
  const raw = String(fieldValue.integerValue).trim();
  if (!/^-?\d+$/.test(raw)) return { valid: false, value: 0 };
  const parsed = Number(raw);
  if (!Number.isSafeInteger(parsed) || parsed < 0) return { valid: false, value: 0 };
  return { valid: true, value: parsed };
}
async function firestoreCountByFieldInTx(collection, field, value, env, token, transactionId) {
  const r = await fetch(`${firestoreBase(env)}:runAggregationQuery`, {
    method: "POST",
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    body: JSON.stringify({
      transaction: transactionId,
      structuredAggregationQuery: {
        structuredQuery: {
          from: [{ collectionId: collection }],
          where: {
            fieldFilter: {
              field: { fieldPath: field },
              op: "EQUAL",
              value: stringValue(value),
            },
          },
        },
        aggregations: [{ alias: "cnt", count: {} }],
      },
    }),
  });
  if (!r.ok) {
    const body = (r.status === 400 || r.status === 409) ? await r.text().catch(() => "") : "";
    if (r.status === 409 || (r.status === 400 && body.includes("ABORTED"))) {
      const err = httpError(409, "transaction_contention");
      err.retryableTx = true;
      throw err;
    }
    throw httpError(409, "counter_reconciliation_required");
  }
  const rows = await r.json().catch(() => null);
  const rawCnt = rows?.[0]?.result?.aggregateFields?.cnt?.integerValue;
  if (rawCnt == null || !/^\d+$/.test(String(rawCnt).trim())) {
    throw httpError(409, "counter_reconciliation_required");
  }
  const parsed = Number(rawCnt);
  if (!Number.isSafeInteger(parsed) || parsed < 0) {
    throw httpError(409, "counter_reconciliation_required");
  }
  return parsed;
}
async function incrementReel(reelId, field, amount, env, token) {
  const document = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/reels/${reelId}`;
  const r = await fetch(`${firestoreBase(env)}:commit`, {
    method: "POST",
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    body: JSON.stringify({
      writes: [
        {
          update: { name: document },
          updateMask: { fieldPaths: [] },
          updateTransforms: [
            { fieldPath: field, increment: { integerValue: String(amount) } },
            { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
          ],
          currentDocument: { exists: true },
        },
      ],
    }),
  });
  if (r.status === 404 || r.status === 400) throw httpError(404, "reel_not_found");
  if (!r.ok) throw new Error("firestore_increment_failed");
}

async function parseJsonBody(request) {
  let body;
  try {
    body = await request.json();
  } catch (_) {
    throw httpError(400, "invalid_json");
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    throw httpError(400, "invalid_json");
  }
  return body;
}

function strictExtension(name) {
  const trimmed = String(name || "").trim().toLowerCase();
  const dotIdx = trimmed.lastIndexOf(".");
  if (dotIdx <= 0 || dotIdx === trimmed.length - 1) return "";
  const ext = trimmed.slice(dotIdx + 1);
  return ALLOWED_EXTENSIONS.has(ext) ? ext : "";
}
function validId(value) {
  const id = String(value || "");
  if (!/^[A-Za-z0-9_-]{10,80}$/.test(id)) throw httpError(400, "invalid_reel");
  return id;
}
function validDocId(value, code = "invalid_id") {
  const id = String(value || "").trim();
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(id)) throw httpError(400, code);
  return id;
}
function stringValue(value) {
  return { stringValue: String(value) };
}
function integerValue(value) {
  return { integerValue: String(Math.trunc(value)) };
}
function timestampValue(value) {
  return { timestampValue: value.toISOString() };
}
function urlsFromReel(document) {
  const fields = document?.fields || {};
  const values = [fields.videoUrl?.stringValue, fields.thumbnailUrl?.stringValue];
  const qualities = fields.qualityUrls?.mapValue?.fields || {};
  for (const quality of Object.values(qualities)) values.push(quality?.stringValue);
  return values.filter((value) => typeof value === "string" && value.length > 0);
}
function r2Key(value, env) {
  try {
    const publicBase = new URL(env.R2_PUBLIC_BASE_URL);
    const url = new URL(value);
    if (url.origin !== publicBase.origin) return null;
    const key = decodeURIComponent(url.pathname.replace(/^\//, ""));
    return key.startsWith("reels/") || key.startsWith("properties/") ? key : null;
  } catch (_) {
    return null;
  }
}
function httpError(status, message) {
  const error = new Error(message);
  error.status = status;
  return error;
}
function isAllowedOrigin(origin) {
  if (!origin) return false;
  if (ALLOWED_WEB_ORIGINS.has(origin)) return true;
  return /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i.test(origin);
}
function corsHeaders(request) {
  const origin = request.headers.get("origin");
  const base = {
    "access-control-allow-headers": "Authorization, Content-Type",
    "access-control-allow-methods": "GET, POST, OPTIONS",
    "vary": "Origin",
  };
  if (origin && isAllowedOrigin(origin)) {
    return { ...base, "access-control-allow-origin": origin };
  }
  return base;
}
function json(value, status, headers) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { ...headers, "content-type": "application/json; charset=utf-8" },
  });
}
function base64Url(value) {
  return base64UrlBytes(new TextEncoder().encode(value));
}
function base64UrlBytes(bytes) {
  let text = "";
  for (const byte of bytes) text += String.fromCharCode(byte);
  return btoa(text).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}
function decodeBase64UrlToBytes(segment) {
  const normalized = segment.replace(/-/g, "+").replace(/_/g, "/");
  const padLen = (4 - (normalized.length % 4)) % 4;
  const raw = atob(normalized + "=".repeat(padLen));
  return Uint8Array.from(raw, (ch) => ch.charCodeAt(0));
}
function decodeBase64UrlToString(segment) {
  return new TextDecoder().decode(decodeBase64UrlToBytes(segment));
}
function pemBytes(pem) {
  const raw = atob(pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, ""));
  return Uint8Array.from(raw, (character) => character.charCodeAt(0));
}
async function sha256(value) {
  const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(hash)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}
