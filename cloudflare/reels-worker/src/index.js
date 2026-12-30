const PRODUCTION_PROJECT_ID = "aqar-9f3f9";
const FORBIDDEN_STAGING_PROJECT_ID = "aqar-bookings-test-20261009";
const FORBIDDEN_STAGING_R2_HOST = "pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev";

const DEFAULT_LIMITS = {
  minBytes: 50 * 1024,
  adminMaxBytes: 100 * 1024 * 1024,
  propertyMaxBytes: 50 * 1024 * 1024,
  minSizeKb: 50,
  adminMaxSizeMb: 100,
  propertyMaxSizeMb: 50,
  maxDurationSeconds: 30,
  allowedExtensions: ["mp4", "mov", "m4v"],
};

const HARD_CEILINGS = {
  minBytesFloor: 1024,
  minBytesCeiling: 1024 * 1024,
  adminMaxBytes: 100 * 1024 * 1024,
  propertyMaxBytes: 50 * 1024 * 1024,
  minDurationSeconds: 5,
  maxDurationSeconds: 300,
};

const PROPERTY_QUOTA = {
  dailyMaxCount: 5,
  dailyMaxBytes: 200 * 1024 * 1024,
  cooldownMs: 15 * 1000,
};

const PENDING_UPLOAD_TTL_MS = 15 * 60 * 1000;
const ORPHAN_CLEANUP_BATCH_LIMIT = 20;

const EXTENSION_TO_MIME = Object.freeze({
  mp4: "video/mp4",
  mov: "video/quicktime",
  m4v: "video/x-m4v",
});

const ALLOWED_MIMES = new Set(Object.values(EXTENSION_TO_MIME));
const ALLOWED_EXTENSIONS = new Set(Object.keys(EXTENSION_TO_MIME));

const EVENTS = Object.freeze({
  view: "views",
  completion: "completions",
  share: "shares",
  propertyClick: "propertyClicks",
  officeClick: "officeClicks",
  externalClick: "externalClicks",
});

const EVENT_DEDUP_WINDOWS_MS = Object.freeze({
  view: 300 * 1000,
  completion: 60 * 1000,
  share: 60 * 1000,
  propertyClick: 60 * 1000,
  officeClick: 60 * 1000,
  externalClick: 60 * 1000,
});

const ALLOWED_WEB_ORIGINS = new Set([
  "https://aqarat-alanbar.web.app",
  "https://aqar-9f3f9.web.app",
  "https://aqar-9f3f9.firebaseapp.com",
  "https://aysar93.github.io",
]);

const GOOGLE_JWK_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";

let cachedGoogleToken = null;
let cachedJwks = null;
let lastForcedJwksFetchAt = 0;

export function setJwksForTesting(keysByKid, ttlSeconds = 3600) {
  cachedJwks = keysByKid
    ? { keysByKid, expiresAt: Date.now() + ttlSeconds * 1000 }
    : null;
}

function assertProductionEnvironment(env) {
  if (!env || typeof env !== "object") {
    throw httpError(500, "production_env_missing");
  }
  if (env.ENVIRONMENT !== "production") {
    throw httpError(500, "invalid_worker_environment");
  }
  if (
    env.FIREBASE_PROJECT_ID === FORBIDDEN_STAGING_PROJECT_ID ||
    env.FIREBASE_PROJECT_ID !== PRODUCTION_PROJECT_ID
  ) {
    throw httpError(500, "production_firebase_project_mismatch");
  }
  if (!env.FIREBASE_WEB_API_KEY) {
    throw httpError(500, "missing_firebase_api_key");
  }
  let r2Url;
  try {
    r2Url = new URL(env.R2_PUBLIC_BASE_URL || "");
  } catch (_) {
    throw httpError(500, "invalid_r2_base_url");
  }
  if (r2Url.protocol !== "https:" || r2Url.host === FORBIDDEN_STAGING_R2_HOST) {
    throw httpError(500, "production_r2_host_mismatch");
  }
}

export default {
  async fetch(request, env) {
    const cors = corsHeaders(request);
    const origin = request.headers.get("origin");
    if (request.method === "OPTIONS") {
      if (origin && !isAllowedOrigin(origin)) {
        return json({ error: "forbidden_origin" }, 403, cors);
      }
      return new Response(null, { status: 204, headers: cors });
    }
    if (origin && !isAllowedOrigin(origin)) {
      return json({ error: "forbidden_origin" }, 403, cors);
    }

    try {
      assertProductionEnvironment(env);
      const url = new URL(request.url);
      if (request.method === "GET" && url.pathname === "/health") {
        return json(
          {
            ok: true,
            service: "aqar-reels-api",
            environment: "production",
            firebaseProjectId: env.FIREBASE_PROJECT_ID,
          },
          200,
          cors,
        );
      }
      if (request.method === "POST" && url.pathname === "/upload") {
        return await upload(request, url, env, cors);
      }
      if (request.method === "POST" && url.pathname === "/confirm-upload") {
        return await confirmUpload(request, env, cors);
      }
      if (request.method === "POST" && url.pathname === "/cleanup-orphans") {
        return await cleanupOrphans(request, env, cors);
      }
      if (request.method === "POST" && url.pathname === "/delete-property-video") {
        return await deletePropertyVideo(request, env, cors);
      }
      if (request.method === "POST" && url.pathname === "/delete-unlinked-video") {
        return await deleteUnlinkedVideo(request, env, cors);
      }
      if (request.method === "POST" && url.pathname === "/delete") {
        return await deleteReel(request, env, cors);
      }
      if (request.method === "POST" && url.pathname === "/event") {
        return await trackEvent(request, env, cors);
      }
      if (request.method === "POST" && url.pathname === "/interaction") {
        return await toggleInteraction(request, env, cors);
      }
      if (request.method === "POST" && url.pathname === "/report") {
        return await reportReel(request, env, cors);
      }
      return json({ error: "not_found" }, 404, cors);
    } catch (error) {
      const status = error.status || 500;
      const message =
        status >= 500 && status === 500 && !error.status ? "internal_error" : error.message;
      return json({ error: message || "internal_error" }, status, cors);
    }
  },
};

function sanitizeReelSettings(doc) {
  const fields = doc?.fields || {};
  const intVal = (key, fallback) => {
    const raw = Number(
      fields[key]?.integerValue ?? fields[key]?.doubleValue ?? fallback,
    );
    return Number.isFinite(raw) ? Math.round(raw) : fallback;
  };
  const boolVal = (key, fallback) => {
    if (fields[key]?.booleanValue === true) return true;
    if (fields[key]?.booleanValue === false) return false;
    return fallback;
  };

  const rawMinKb = intVal("minSizeKb", DEFAULT_LIMITS.minSizeKb);
  const rawAdminMb = intVal(
    "adminMaxSizeMb",
    intVal("maxVideoSizeMb", DEFAULT_LIMITS.adminMaxSizeMb),
  );
  const rawPropMb = intVal("propertyMaxSizeMb", DEFAULT_LIMITS.propertyMaxSizeMb);
  const rawDuration = intVal("maxDurationSeconds", DEFAULT_LIMITS.maxDurationSeconds);

  const minBytes = Math.min(
    HARD_CEILINGS.minBytesCeiling,
    Math.max(HARD_CEILINGS.minBytesFloor, rawMinKb * 1024),
  );
  const adminMaxBytes = Math.min(
    HARD_CEILINGS.adminMaxBytes,
    Math.max(1024 * 1024, rawAdminMb * 1024 * 1024),
  );
  const propertyMaxBytes = Math.min(
    HARD_CEILINGS.propertyMaxBytes,
    Math.max(1024 * 1024, rawPropMb * 1024 * 1024),
  );
  const maxDurationSeconds = Math.min(
    HARD_CEILINGS.maxDurationSeconds,
    Math.max(HARD_CEILINGS.minDurationSeconds, rawDuration),
  );

  const rawExts = fields.allowedExtensions?.arrayValue?.values || [];
  const parsedExts = [];
  for (const item of rawExts) {
    const ext = String(item?.stringValue || "").trim().toLowerCase().replace(/^\.+/, "");
    if (ALLOWED_EXTENSIONS.has(ext) && !parsedExts.includes(ext)) {
      parsedExts.push(ext);
    }
  }

  return {
    uploadsEnabled: boolVal("uploadsEnabled", true),
    minBytes,
    adminMaxBytes,
    propertyMaxBytes,
    maxDurationSeconds,
    allowedExtensions: new Set(
      parsedExts.length ? parsedExts : DEFAULT_LIMITS.allowedExtensions,
    ),
  };
}

async function loadReelSettings(env, token) {
  try {
    const doc = await firestoreGet("settings/reels", env, token);
    return sanitizeReelSettings(doc);
  } catch (_) {
    return sanitizeReelSettings(null);
  }
}

async function reservePropertyUploadQuota(uid, requestedBytes, nowMs, env, token) {
  const day = new Date(nowMs).toISOString().slice(0, 10);
  const quotaPath = `property_video_upload_limits/${uid}_${day}`;
  const docName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${quotaPath}`;

  return await runFirestoreTx(env, token, async (txId) => {
    const existing = await firestoreGet(quotaPath, env, token, txId);
    const fields = existing?.fields || {};
    const prevCount = Number(fields.count?.integerValue || 0);
    const prevBytes = Number(fields.bytes?.integerValue || 0);
    const lastUploadMs = Number(fields.lastUploadMs?.integerValue || 0);

    if (lastUploadMs && nowMs - lastUploadMs < PROPERTY_QUOTA.cooldownMs) {
      throw httpError(429, "upload_rate_limited");
    }
    if (
      prevCount >= PROPERTY_QUOTA.dailyMaxCount ||
      prevBytes + requestedBytes > PROPERTY_QUOTA.dailyMaxBytes
    ) {
      throw httpError(429, "daily_upload_quota_exceeded");
    }

    const nextFields = {
      uid: stringValue(uid),
      day: stringValue(day),
      count: integerValue(prevCount + 1),
      bytes: integerValue(prevBytes + requestedBytes),
      lastUploadMs: integerValue(nowMs),
    };

    const write = existing
      ? { update: { name: docName, fields: nextFields }, currentDocument: { exists: true } }
      : { update: { name: docName, fields: nextFields }, currentDocument: { exists: false } };

    return {
      writes: [write],
      result: { quotaPath, reservedBytes: requestedBytes },
    };
  });
}

async function adjustReservedPropertyUploadBytes(quotaPath, deltaBytes, env, token) {
  if (!quotaPath || !deltaBytes) return;
  const docName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${quotaPath}`;
  await runFirestoreTx(env, token, async (txId) => {
    const existing = await firestoreGet(quotaPath, env, token, txId);
    if (!existing) return { writes: [], result: null };
    const fields = existing.fields || {};
    const prevBytes = Number(fields.bytes?.integerValue || 0);
    const nextBytes = Math.max(0, prevBytes + deltaBytes);
    if (nextBytes > PROPERTY_QUOTA.dailyMaxBytes) {
      throw httpError(429, "daily_upload_quota_exceeded");
    }
    return {
      writes: [
        {
          update: { name: docName, fields: { ...fields, bytes: integerValue(nextBytes) } },
          currentDocument: { exists: true },
        },
      ],
      result: { bytes: nextBytes },
    };
  });
}

async function releasePropertyUploadQuota(quotaPath, reservedBytes, env, token) {
  if (!quotaPath) return;
  const docName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${quotaPath}`;
  try {
    await runFirestoreTx(env, token, async (txId) => {
      const existing = await firestoreGet(quotaPath, env, token, txId);
      if (!existing) return { writes: [], result: null };
      const fields = existing.fields || {};
      const nextCount = Math.max(0, Number(fields.count?.integerValue || 0) - 1);
      const nextBytes = Math.max(0, Number(fields.bytes?.integerValue || 0) - reservedBytes);
      return {
        writes: [
          {
            update: {
              name: docName,
              fields: {
                ...fields,
                count: integerValue(nextCount),
                bytes: integerValue(nextBytes),
                lastUploadMs: integerValue(nextCount > 0 ? Number(fields.lastUploadMs?.integerValue || 0) : 0),
              },
            },
            currentDocument: { exists: true },
          },
        ],
        result: null,
      };
    });
  } catch (_) {}
}

async function upload(request, url, env, cors) {
  const { uid } = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(uid, env, token);
  const settings = await loadReelSettings(env, token);
  if (!settings.uploadsEnabled) {
    throw httpError(403, "uploads_disabled");
  }

  const rawScope = (url.searchParams.get("scope") || "").trim().toLowerCase();
  const rawPropertyId = (url.searchParams.get("propertyId") || "").trim();
  if (rawScope && rawScope !== "reel" && rawScope !== "property") {
    throw httpError(400, "invalid_upload_scope");
  }
  if (rawScope === "reel" && rawPropertyId.length > 0) {
    throw httpError(400, "property_scope_mismatch");
  }
  const isPropertyScope = rawScope === "property" || rawPropertyId.length > 0;
  const scope = isPropertyScope ? "property" : "reel";
  if (!isPropertyScope && !profile.isAdmin) {
    throw httpError(403, "admin_required");
  }

  let propertyId = null;
  if (isPropertyScope) {
    propertyId = validDocId(rawPropertyId, "property_required");
    const propertyDoc = await firestoreGet(`properties/${propertyId}`, env, token);
    if (!propertyDoc) throw httpError(404, "property_not_found");
    if (!profile.isAdmin && !ownsProperty(propertyDoc, uid)) {
      throw httpError(403, "property_ownership_required");
    }
  }

  const contentType = (request.headers.get("content-type") || "")
    .split(";")[0]
    .trim()
    .toLowerCase();
  if (!ALLOWED_MIMES.has(contentType)) {
    throw httpError(400, "unsupported_video_type");
  }

  const rawFileName = url.searchParams.get("fileName") || "";
  const requestedExt = rawFileName ? strictExtension(rawFileName) : "mp4";
  if (!requestedExt || !settings.allowedExtensions.has(requestedExt)) {
    throw httpError(400, "unsupported_video_type");
  }
  if (rawFileName && EXTENSION_TO_MIME[requestedExt] !== contentType) {
    throw httpError(400, "unsupported_video_type");
  }

  const maxBytes =
    isPropertyScope || !profile.isAdmin
      ? settings.propertyMaxBytes
      : settings.adminMaxBytes;
  const headerLength = Number(request.headers.get("content-length") || "0");
  if (Number.isFinite(headerLength) && headerLength > maxBytes) {
    throw httpError(413, "video_too_large");
  }
  if (Number.isFinite(headerLength) && headerLength > 0 && headerLength < settings.minBytes) {
    throw httpError(400, "video_too_small");
  }

  let reservedQuota = null;
  const initialEstimate = Number.isFinite(headerLength) && headerLength > 0 ? headerLength : 0;
  if (isPropertyScope && !profile.isAdmin) {
    reservedQuota = await reservePropertyUploadQuota(uid, initialEstimate, Date.now(), env, token);
  }

  let bytes;
  let durationInfo;
  try {
    bytes = await readBoundedBody(request, maxBytes);
    if (!bytes.byteLength) throw httpError(400, "empty_video");
    if (bytes.byteLength < settings.minBytes) throw httpError(400, "video_too_small");
    if (!isValidVideoSignature(bytes, contentType)) {
      throw httpError(400, "invalid_video_content");
    }

    durationInfo = parseIsoBmffDurationSeconds(bytes);
    if (!durationInfo) {
      throw httpError(400, "unreadable_video_duration");
    }
    if (durationInfo.effectiveSeconds > settings.maxDurationSeconds) {
      throw httpError(400, "video_duration_exceeded");
    }

    if (reservedQuota && bytes.byteLength !== reservedQuota.reservedBytes) {
      await adjustReservedPropertyUploadBytes(
        reservedQuota.quotaPath,
        bytes.byteLength - reservedQuota.reservedBytes,
        env,
        token,
      );
      reservedQuota.reservedBytes = bytes.byteLength;
    }

    const nowMs = Date.now();
    const uploadId = `u_${nowMs}_${crypto.randomUUID().slice(0, 8)}`;
    const prefix = isPropertyScope
      ? `properties/${propertyId}/${uid}`
      : "reels/original";
    const key = `${prefix}/${nowMs}_${crypto.randomUUID().slice(0, 8)}.${requestedExt}`;

    await env.REELS_BUCKET.put(key, bytes, {
      httpMetadata: {
        contentType,
        cacheControl: "public, max-age=31536000, immutable",
      },
      customMetadata: {
        uid,
        scope,
        propertyId: propertyId || "",
        uploadId,
      },
    });

    const base = env.R2_PUBLIC_BASE_URL.replace(/\/$/, "");
    const publicUrl = `${base}/${key}`;

    await firestoreSet(
      `pending_video_uploads/${uploadId}`,
      {
        uploadId: stringValue(uploadId),
        key: stringValue(key),
        publicUrl: stringValue(publicUrl),
        uid: stringValue(uid),
        scope: stringValue(scope),
        propertyId: stringValue(propertyId || ""),
        status: stringValue("pending"),
        quotaPath: stringValue(reservedQuota ? reservedQuota.quotaPath : ""),
        reservedBytes: integerValue(reservedQuota ? reservedQuota.reservedBytes : 0),
        quotaReleased: { booleanValue: false },
        createdAtMs: integerValue(nowMs),
        expiresAtMs: integerValue(nowMs + PENDING_UPLOAD_TTL_MS),
      },
      env,
      token,
    );

    return json(
      {
        key,
        publicUrl,
        uploadId,
        scope,
        propertyId,
        bytes: bytes.byteLength,
        durationSeconds: Number(durationInfo.effectiveSeconds.toFixed(2)),
        environment: "production",
      },
      201,
      cors,
    );
  } catch (err) {
    if (reservedQuota) {
      await releasePropertyUploadQuota(
        reservedQuota.quotaPath,
        reservedQuota.reservedBytes,
        env,
        token,
      );
    }
    throw err;
  }
}

async function isUrlLinkedInFirestore(publicUrl, propertyId, env, token, excludeReelId = null) {
  if (!publicUrl) return false;
  if (propertyId) {
    const propDoc = await firestoreGet(`properties/${propertyId}`, env, token);
    if ((propDoc?.fields?.videoUrl?.stringValue || "").trim() === publicUrl) {
      return true;
    }
  }
  const linkedProps = await firestoreQuery("properties", "videoUrl", publicUrl, env, token);
  if (linkedProps.length > 0) return true;
  const linkedReels = await findReelsReferencingUrl(publicUrl, env, token);
  const excludedIds = new Set();
  if (propertyId) excludedIds.add(`property_${propertyId}`);
  if (excludeReelId) excludedIds.add(excludeReelId);
  const remainingReels = excludedIds.size
    ? linkedReels.filter((doc) => {
        const docId = String(doc?.name || "").split("/").pop();
        return !excludedIds.has(docId);
      })
    : linkedReels;
  return remainingReels.length > 0;
}

async function confirmUpload(request, env, cors) {
  const { uid } = await authenticatedUser(request, env);
  const body = await parseJsonBody(request);
  const uploadId = validDocId(body.uploadId, "invalid_upload_id");
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(uid, env, token);

  const pendingPath = `pending_video_uploads/${uploadId}`;
  const doc = await firestoreGet(pendingPath, env, token);
  if (!doc) {
    return json({ ok: true, alreadyConfirmed: true }, 200, cors);
  }

  const ownerUid = doc.fields?.uid?.stringValue || "";
  if (!profile.isAdmin && ownerUid !== uid) {
    throw httpError(403, "forbidden");
  }

  const publicUrl = (doc.fields?.publicUrl?.stringValue || "").trim();
  const propertyId = (doc.fields?.propertyId?.stringValue || "").trim();
  const linked = await isUrlLinkedInFirestore(publicUrl, propertyId, env, token);
  if (!linked) {
    return json({ ok: true, confirmed: false, pending: true }, 200, cors);
  }

  const fullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${pendingPath}`;
  const confirmed = await runFirestoreTx(env, token, async (txId) => {
    const fresh = await firestoreGet(pendingPath, env, token, txId);
    if (!fresh) return { result: false, writes: [] };
    return {
      result: true,
      writes: [{ delete: fullName, currentDocument: { exists: true } }],
    };
  });
  return json(
    confirmed
      ? { ok: true, confirmed: true, uploadId }
      : { ok: true, alreadyConfirmed: true },
    200,
    cors,
  );
}

async function cleanupOrphans(request, env, cors) {
  const { uid } = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(uid, env, token);
  if (!profile.isAdmin) throw httpError(403, "admin_required");

  const docs = await firestoreQueryLimited(
    "pending_video_uploads",
    ORPHAN_CLEANUP_BATCH_LIMIT,
    env,
    token,
  );
  const nowMs = Date.now();
  const stats = {
    scanned: docs.length,
    deleted: 0,
    retained: 0,
    activeSkipped: 0,
    errors: 0,
  };

  for (const doc of docs) {
    const docId = doc.name?.split("/").pop();
    if (!docId) continue;
    const fields = doc.fields || {};
    const expiresAtMs = Number(fields.expiresAtMs?.integerValue || 0);
    if (expiresAtMs > nowMs) {
      stats.activeSkipped++;
      continue;
    }

    const key = (fields.key?.stringValue || "").trim();
    const publicUrl = (fields.publicUrl?.stringValue || "").trim();
    const propertyId = (fields.propertyId?.stringValue || "").trim();
    try {
      const linked = await isUrlLinkedInFirestore(publicUrl, propertyId, env, token);
      if (linked) {
        await firestoreDelete(`pending_video_uploads/${docId}`, env, token);
        stats.retained++;
        continue;
      }

      if (key && !key.includes("..") && (key.startsWith("properties/") || key.startsWith("reels/"))) {
        await env.REELS_BUCKET.delete(key);
      }
      await firestoreDelete(`pending_video_uploads/${docId}`, env, token);
      stats.deleted++;
    } catch (_) {
      stats.errors++;
    }
  }

  return json({ ok: true, ...stats }, 200, cors);
}

async function deleteUnlinkedVideo(request, env, cors) {
  const { uid } = await authenticatedUser(request, env);
  const body = await parseJsonBody(request);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(uid, env, token);

  const rawUrl = String(body.videoUrl || "").trim();
  const rawKey = String(body.key || "").trim();
  const candidateKey = rawUrl ? r2Key(rawUrl, env) : rawKey;
  if (!candidateKey || candidateKey.includes("..") || (!candidateKey.startsWith("properties/") && !candidateKey.startsWith("reels/"))) {
    throw httpError(400, "invalid_video_reference");
  }

  let propertyId = "";
  if (candidateKey.startsWith("properties/")) {
    const parts = candidateKey.split("/");
    if (parts.length < 4) throw httpError(400, "invalid_video_reference");
    propertyId = parts[1];
    const bodyPropId = typeof body.propertyId === "string" ? body.propertyId.trim() : "";
    if (bodyPropId && bodyPropId !== propertyId) {
      throw httpError(403, "property_ownership_required");
    }
    const keyOwnerUid = parts[2];
    if (!profile.isAdmin && keyOwnerUid !== uid) {
      throw httpError(403, "property_ownership_required");
    }
  } else if (!profile.isAdmin) {
    throw httpError(403, "admin_required");
  }

  const base = env.R2_PUBLIC_BASE_URL.replace(/\/$/, "");
  const canonicalUrl = `${base}/${candidateKey}`;
  if (await isUrlLinkedInFirestore(canonicalUrl, propertyId, env, token)) {
    return json({ ok: true, deletedObjects: 0, retained: true, quotaRefunded: false }, 200, cors);
  }

  await env.REELS_BUCKET.delete(candidateKey);

  let uploadId = typeof body.uploadId === "string" ? body.uploadId.trim() : "";
  if (uploadId && !/^[A-Za-z0-9_-]{1,128}$/.test(uploadId)) {
    throw httpError(400, "invalid_upload_id");
  }
  if (!uploadId) {
    const matches = await firestoreQuery("pending_video_uploads", "publicUrl", canonicalUrl, env, token);
    if (matches.length > 0) {
      uploadId = String(matches[0].name || "").split("/").pop() || "";
    }
  }

  let quotaRefunded = false;
  if (uploadId) {
    const pendingPath = `pending_video_uploads/${uploadId}`;
    const pendingFullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${pendingPath}`;
    quotaRefunded = await runFirestoreTx(env, token, async (txId) => {
      const pendingDoc = await firestoreGet(pendingPath, env, token, txId);
      if (!pendingDoc) return { result: false, writes: [] };
      const pf = pendingDoc.fields || {};
      const pUid = pf.uid?.stringValue || "";
      const pKey = pf.key?.stringValue || "";
      const pStatus = pf.status?.stringValue || "pending";
      const pReleased = pf.quotaReleased?.booleanValue === true;
      const pPropId = pf.propertyId?.stringValue || "";
      if (
        (!profile.isAdmin && pUid !== uid) ||
        pKey !== candidateKey ||
        (propertyId && pPropId && pPropId !== propertyId) ||
        pStatus !== "pending" ||
        pReleased
      ) {
        return { result: false, writes: [] };
      }

      const writes = [
        { delete: pendingFullName, currentDocument: { exists: true } },
      ];
      let refunded = false;
      const quotaPath = pf.quotaPath?.stringValue || "";
      const reservedBytes = Number(pf.reservedBytes?.integerValue || 0);
      if (quotaPath && pUid) {
        const qDoc = await firestoreGet(quotaPath, env, token, txId);
        if (qDoc) {
          const qf = qDoc.fields || {};
          const prevCount = Number(qf.count?.integerValue || 0);
          const prevBytes = Number(qf.bytes?.integerValue || 0);
          const qFullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${quotaPath}`;
          writes.push({
            update: {
              name: qFullName,
              fields: {
                ...qf,
                count: integerValue(Math.max(0, prevCount - 1)),
                bytes: integerValue(Math.max(0, prevBytes - reservedBytes)),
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
  return json({ ok: true, deletedObjects: 1, key: candidateKey, quotaRefunded }, 200, cors);
}

async function deletePropertyVideo(request, env, cors) {
  const { uid } = await authenticatedUser(request, env);
  const body = await parseJsonBody(request);
  const propertyId = validDocId(body.propertyId, "property_required");

  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(uid, env, token);
  const propertyDoc = await firestoreGet(`properties/${propertyId}`, env, token);
  if (propertyDoc && !profile.isAdmin && !ownsProperty(propertyDoc, uid)) {
    throw httpError(403, "property_ownership_required");
  }

  const rawUrl = String(body.videoUrl || "").trim();
  const rawKey = String(body.key || "").trim();
  const candidateKey = rawUrl ? r2Key(rawUrl, env) : rawKey;
  if (!candidateKey) {
    return json({ ok: true, deletedObjects: 0 }, 200, cors);
  }

  const expectedPrefix = `properties/${propertyId}/`;
  if (candidateKey.includes("..") || !candidateKey.startsWith(expectedPrefix)) {
    throw httpError(403, "property_video_scope_mismatch");
  }

  if (!propertyDoc && !profile.isAdmin) {
    const keyOwnerPrefix = `properties/${propertyId}/${uid}/`;
    if (!candidateKey.startsWith(keyOwnerPrefix)) {
      throw httpError(403, "property_ownership_required");
    }
  }

  const base = env.R2_PUBLIC_BASE_URL.replace(/\/$/, "");
  const canonicalUrl = `${base}/${candidateKey}`;
  if (await isUrlLinkedInFirestore(canonicalUrl, propertyId, env, token)) {
    return json({ ok: true, deletedObjects: 0, retained: true }, 200, cors);
  }

  await env.REELS_BUCKET.delete(candidateKey);
  return json({ ok: true, deletedObjects: 1 }, 200, cors);
}

async function deleteReel(request, env, cors) {
  const { uid } = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(uid, env, token);
  if (!profile.isAdmin) throw httpError(403, "admin_required");

  const body = await parseJsonBody(request);
  const reelId = validId(body.reelId);
  const existing = await firestoreGet(`reels/${reelId}`, env, token);
  if (!existing) return json({ ok: true, deletedObjects: 0 }, 200, cors);

  const candidateUrls = urlsFromReel(existing);
  await firestoreDelete(`reels/${reelId}`, env, token);

  for (const collection of ["reel_likes", "reel_saves", "reel_reports", "reel_event_dedup"]) {
    const docs = await firestoreQuery(collection, "reelId", reelId, env, token);
    await Promise.all(
      docs.map((doc) => {
        const relPath = String(doc?.name || "").split("/documents/")[1];
        return relPath ? firestoreDelete(relPath, env, token) : Promise.resolve();
      }),
    );
  }

  let deletedObjects = 0;
  for (const candidateUrl of new Set(candidateUrls)) {
    const key = r2Key(candidateUrl, env);
    if (!key) continue;
    const linked = await isUrlLinkedInFirestore(candidateUrl, null, env, token, reelId);
    if (linked) continue;
    await env.REELS_BUCKET.delete(key);
    deletedObjects++;
  }
  return json({ ok: true, deletedObjects }, 200, cors);
}

async function trackEvent(request, env, cors) {
  const body = await parseJsonBody(request);
  const reelId = validId(body.reelId);
  const event = typeof body.event === "string" ? body.event.trim() : "";
  const field = Object.prototype.hasOwnProperty.call(EVENTS, event) ? EVENTS[event] : null;
  if (!field) throw httpError(400, "invalid_event");

  const token = await googleAccessToken(env);
  const ip = request.headers.get("cf-connecting-ip") || "unknown";
  const windowMs = EVENT_DEDUP_WINDOWS_MS[event] || 60000;
  const dedupKey = await sha256(`${ip}:${reelId}:${event}:${Math.floor(Date.now() / windowMs)}`);
  const dedupPath = `reel_event_dedup/${dedupKey}`;
  const dedupFull = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${dedupPath}`;
  const reelPath = `reels/${reelId}`;
  const reelFull = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${reelPath}`;
  const now = new Date();

  const result = await runFirestoreTx(env, token, async (txId) => {
    const [dedupDoc, reelDoc] = await Promise.all([
      firestoreGet(dedupPath, env, token, txId),
      firestoreGet(reelPath, env, token, txId),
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
            { fieldPath: field, increment: { integerValue: "1" } },
            { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
          ],
          currentDocument: { exists: true },
        },
      ],
    };
  });
  return json(result, 200, cors);
}

async function toggleInteraction(request, env, cors) {
  const { uid } = await authenticatedUser(request, env);
  const body = await parseJsonBody(request);
  const reelId = validId(body.reelId);
  const type = body.type;
  if (type !== "like" && type !== "save") throw httpError(400, "invalid_interaction");

  const token = await googleAccessToken(env);
  await getActiveUserProfile(uid, env, token);

  const collection = type === "like" ? "reel_likes" : "reel_saves";
  const field = type === "like" ? "likes" : "saves";
  const docId = `${uid}_${reelId}`;
  const path = `${collection}/${docId}`;
  const docFullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${path}`;
  const reelFullName = `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/reels/${reelId}`;

  const result = await runFirestoreTx(env, token, async (txId) => {
    const [reelDoc, interactionDoc] = await Promise.all([
      firestoreGet(`reels/${reelId}`, env, token, txId),
      firestoreGet(path, env, token, txId),
    ]);
    if (!reelDoc) throw httpError(404, "reel_not_found");
    const active = Boolean(interactionDoc);
    const parsedCounter = parseNonNegativeCounter(reelDoc.fields?.[field]);
    const baseCount = parsedCounter.valid
      ? parsedCounter.value
      : await firestoreCountByFieldInTx(collection, "reelId", reelId, env, token, txId);
    const nextCount = active ? Math.max(0, baseCount - 1) : baseCount + 1;
    const now = new Date();
    const writes = [];
    if (active) {
      writes.push({
        delete: docFullName,
        currentDocument: { exists: true },
      });
    } else {
      writes.push({
        update: {
          name: docFullName,
          fields: {
            reelId: stringValue(reelId),
            userId: stringValue(uid),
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
          [field]: integerValue(nextCount),
          updatedAt: timestampValue(now),
        },
      },
      updateMask: { fieldPaths: [field, "updatedAt"] },
      currentDocument: { exists: true },
    });
    return { result: { ok: true, active: !active }, writes };
  });
  return json(result, 200, cors);
}

async function reportReel(request, env, cors) {
  const { uid } = await authenticatedUser(request, env);
  const body = await parseJsonBody(request);
  const reelId = validId(body.reelId);
  const reason = String(body.reason || "").trim().slice(0, 120);
  const details = String(body.details || "").trim().slice(0, 500);
  if (!reason) throw httpError(400, "reason_required");

  const token = await googleAccessToken(env);
  await getActiveUserProfile(uid, env, token);
  const reelDoc = await firestoreGet(`reels/${reelId}`, env, token);
  if (!reelDoc) throw httpError(404, "reel_not_found");

  const docId = `${uid}_${reelId}`;
  const path = `reel_reports/${docId}`;
  if (await firestoreExists(path, env, token)) {
    return json({ ok: true, duplicate: true }, 200, cors);
  }

  await firestoreSet(
    path,
    {
      reelId: stringValue(reelId),
      reelTitle: stringValue(reelDoc.fields?.title?.stringValue || ""),
      thumbnailUrl: stringValue(reelDoc.fields?.thumbnailUrl?.stringValue || ""),
      userId: stringValue(uid),
      reason: stringValue(reason),
      details: stringValue(details),
      status: stringValue("open"),
      createdAt: timestampValue(new Date()),
    },
    env,
    token,
  );
  await incrementReel(reelId, "reports", 1, env, token);
  return json({ ok: true }, 201, cors);
}

async function verifyFirebaseJwt(idToken, env) {
  const parts = idToken.split(".");
  if (parts.length !== 3) throw httpError(401, "invalid_token");

  let header;
  let claims;
  try {
    header = JSON.parse(decodeBase64UrlToString(parts[0]));
    claims = JSON.parse(decodeBase64UrlToString(parts[1]));
  } catch (_) {
    throw httpError(401, "invalid_token");
  }

  if (header?.alg !== "RS256" || typeof header.kid !== "string" || !header.kid) {
    throw httpError(401, "invalid_token");
  }

  const nowSec = Math.floor(Date.now() / 1000);
  const project = env.FIREBASE_PROJECT_ID;
  if (
    claims?.aud !== project ||
    claims?.iss !== `https://securetoken.google.com/${project}` ||
    typeof claims?.sub !== "string" ||
    !claims.sub.trim() ||
    claims.sub.length > 128 ||
    typeof claims?.exp !== "number" ||
    !Number.isFinite(claims.exp) ||
    claims.exp <= nowSec ||
    typeof claims?.iat !== "number" ||
    !Number.isFinite(claims.iat) ||
    claims.iat > nowSec + 300 ||
    (claims?.auth_time != null &&
      (!Number.isFinite(claims.auth_time) || claims.auth_time > nowSec + 300))
  ) {
    throw httpError(401, "invalid_token");
  }
  if (claims?.firebase?.sign_in_provider === "anonymous") {
    throw httpError(403, "registered_account_required");
  }

  let jwk = await getGoogleJwk(header.kid, false);
  if (!jwk) {
    jwk = await getGoogleJwk(header.kid, true);
  }
  if (!jwk) throw httpError(401, "invalid_token");

  try {
    const key = await crypto.subtle.importKey(
      "jwk",
      jwk,
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["verify"],
    );
    const sigBytes = decodeBase64UrlToBytes(parts[2]);
    const signedBytes = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
    const valid = await crypto.subtle.verify("RSASSA-PKCS1-v1_5", key, sigBytes, signedBytes);
    if (!valid) throw httpError(401, "invalid_token");
  } catch (err) {
    if (err.status) throw err;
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

async function txBackoff(attempt) {
  const ms = Math.min(200, 12 * (attempt + 1)) + Math.floor(Math.random() * 20);
  await new Promise((resolve) => setTimeout(resolve, ms));
}

async function runFirestoreTx(env, token, handler) {
  const base = firestoreBase(env);
  const maxAttempts = 10;
  for (let attempt = 0; attempt < maxAttempts; attempt++) {
    const beginRes = await fetch(`${base}:beginTransaction`, {
      method: "POST",
      headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
      body: JSON.stringify({ options: { readWrite: {} } }),
    });
    if (!beginRes.ok) throw new Error("firestore_tx_begin_failed");
    const { transaction } = await beginRes.json();

    try {
      const { writes, result } = await handler(transaction);
      if (!writes || writes.length === 0) {
        await fetch(`${base}:rollback`, {
          method: "POST",
          headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
          body: JSON.stringify({ transaction }),
        }).catch(() => {});
        return result;
      }
      const commitRes = await fetch(`${base}:commit`, {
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
        await fetch(`${base}:rollback`, {
          method: "POST",
          headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
          body: JSON.stringify({ transaction }),
        }).catch(() => {});
        throw new Error("firestore_tx_commit_failed");
      }
      return result;
    } catch (err) {
      await fetch(`${base}:rollback`, {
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

function readU32(bytes, offset) {
  return (
    ((bytes[offset] << 24) >>> 0) +
    (bytes[offset + 1] << 16) +
    (bytes[offset + 2] << 8) +
    bytes[offset + 3]
  );
}

function readU64(bytes, offset) {
  const hi = readU32(bytes, offset);
  const lo = readU32(bytes, offset + 4);
  return hi * 4294967296 + lo;
}

function readFourCC(bytes, offset) {
  return String.fromCharCode(
    bytes[offset],
    bytes[offset + 1],
    bytes[offset + 2],
    bytes[offset + 3],
  );
}

function walkBoxes(bytes, start, end, visitor) {
  let offset = start;
  while (offset + 8 <= end) {
    let size = readU32(bytes, offset);
    const type = readFourCC(bytes, offset + 4);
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
              } else if (mdStart + 32 <= mdEnd && version === 1) {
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
  if (!ALLOWED_MIMES.has(contentType)) return false;
  // ISO Base Media (MP4 / MOV / M4V): "ftyp" box at offset 4..8
  return bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70;
}

async function googleAccessToken(env) {
  if (cachedGoogleToken?.expiresAt > Date.now() + 60000) return cachedGoogleToken.value;
  if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) throw new Error("missing_service_account");
  const account = JSON.parse(String(env.FIREBASE_SERVICE_ACCOUNT_JSON).replace(/^\uFEFF/, "").trim());
  if (
    account.project_id === FORBIDDEN_STAGING_PROJECT_ID ||
    account.project_id !== env.FIREBASE_PROJECT_ID ||
    env.FIREBASE_PROJECT_ID !== PRODUCTION_PROJECT_ID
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
async function firestoreQueryLimited(collection, limit, env, token) {
  const structuredQuery = {
    from: [{ collectionId: collection }],
    orderBy: [{ field: { fieldPath: "expiresAtMs" }, direction: "ASCENDING" }],
    limit: Math.max(1, Math.min(50, limit)),
  };
  const r = await fetch(`${firestoreBase(env)}:runQuery`, {
    method: "POST",
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    body: JSON.stringify({ structuredQuery }),
  });
  if (!r.ok) throw new Error("firestore_query_failed");
  const rows = await r.json();
  return rows.map((row) => row.document).filter(Boolean);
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
  return ALLOWED_WEB_ORIGINS.has(origin);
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
