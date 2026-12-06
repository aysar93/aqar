const counters = {
  view: "views",
  completion: "completions",
  share: "shares",
  propertyClick: "propertyClicks",
  officeClick: "officeClicks",
  externalClick: "externalClicks",
};

const ALLOWED_VIDEO_TYPES = new Set([
  "video/mp4",
  "video/quicktime",
  "video/webm",
  "video/x-m4v",
]);

const LIMITS = Object.freeze({
  adminMaxBytes: 100 * 1024 * 1024,
  propertyMaxBytes: 50 * 1024 * 1024,
  minVideoBytes: 12,
  propertyDailyMaxCount: 5,
  propertyDailyMaxBytes: 200 * 1024 * 1024,
  propertyCooldownMs: 15 * 1000,
});

let cachedGoogleToken;

export function resetWorkerCaches() {
  cachedGoogleToken = undefined;
}

export default {
  async fetch(request, env) {
    const headers = corsHeaders(request);
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
    try {
      const url = new URL(request.url);
      if (request.method === "GET" && url.pathname === "/health") {
        return json({ ok: true, service: "aqar-reels-api" }, 200, headers);
      }
      if (request.method !== "POST") return json({ error: "not_found" }, 404, headers);
      if (url.pathname === "/upload") return await upload(request, env, url, headers);
      if (url.pathname === "/event") return await recordEvent(request, env, headers);
      if (url.pathname === "/interaction") return await interaction(request, env, headers);
      if (url.pathname === "/report") return await report(request, env, headers);
      if (url.pathname === "/delete") return await deleteReel(request, env, headers);
      if (url.pathname === "/delete-property-video") return await deletePropertyVideo(request, env, headers);
      return json({ error: "not_found" }, 404, headers);
    } catch (error) {
      const status = error.status || 500;
      return json({ error: status === 500 ? "internal_error" : error.message }, status, headers);
    }
  },
};

async function upload(request, env, url, headers) {
  const user = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(user.uid, env, token);

  const scopeParam = (url.searchParams.get("scope") || "").trim().toLowerCase();
  const propertyIdParam = (url.searchParams.get("propertyId") || "").trim();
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

  const rawType = (request.headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
  if (!ALLOWED_VIDEO_TYPES.has(rawType)) throw httpError(400, "unsupported_video_type");

  const maxBytes = profile.isAdmin ? LIMITS.adminMaxBytes : LIMITS.propertyMaxBytes;
  const declaredSize = Number(request.headers.get("content-length") || 0);
  if (Number.isFinite(declaredSize) && declaredSize > maxBytes) {
    throw httpError(413, "video_too_large");
  }

  // Check rate limits & daily quota for non-admin property uploads BEFORE buffering full upload.
  let quotaState = null;
  if (isPropertyUpload && !profile.isAdmin) {
    quotaState = await checkPropertyUploadQuota(user.uid, declaredSize > 0 ? declaredSize : 0, env, token);
  }

  const bytes = await readBoundedBody(request, maxBytes);
  if (bytes.byteLength < LIMITS.minVideoBytes) throw httpError(400, "empty_video");
  if (!isValidVideoSignature(bytes, rawType)) throw httpError(400, "invalid_video_content");

  if (isPropertyUpload && !profile.isAdmin) {
    // Re-check byte quota with exact actual received byte count.
    if (quotaState.bytes + bytes.byteLength > LIMITS.propertyDailyMaxBytes) {
      throw httpError(429, "daily_upload_quota_exceeded");
    }
  }

  const fileName = url.searchParams.get("fileName") || "video.mp4";
  const extension = safeExtension(fileName);
  const key = isPropertyUpload
    ? `properties/${propertyId}/${user.uid}/${Date.now()}-${crypto.randomUUID()}.${extension}`
    : `reels/original/${Date.now()}-${crypto.randomUUID()}.${extension}`;

  await env.REELS_BUCKET.put(key, bytes, {
    httpMetadata: {
      contentType: rawType,
      cacheControl: "public, max-age=31536000, immutable",
    },
    customMetadata: {
      ownerUid: user.uid,
      scope: isPropertyUpload ? "property" : "reel",
      ...(propertyId ? { propertyId } : {}),
    },
  });

  if (isPropertyUpload && !profile.isAdmin && quotaState) {
    await recordPropertyUploadQuota(quotaState, bytes.byteLength, env, token);
  }

  return json(
    {
      publicUrl: `${env.R2_PUBLIC_BASE_URL.replace(/\/$/, "")}/${key}`,
      key,
      scope: isPropertyUpload ? "property" : "reel",
      ...(propertyId ? { propertyId } : {}),
      bytes: bytes.byteLength,
    },
    201,
    headers,
  );
}

async function deletePropertyVideo(request, env, headers) {
  const user = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(user.uid, env, token);

  const body = await request.json();
  const propertyId = validDocId(body.propertyId, "invalid_property_id");
  const propertyDoc = await firestoreGet(`properties/${propertyId}`, env, token);
  if (!propertyDoc && !profile.isAdmin) throw httpError(404, "property_not_found");
  if (!profile.isAdmin && !ownsProperty(propertyDoc, user.uid)) {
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
  const allReels = await firestoreQuery("reels", null, null, env, token);
  const referencedByOtherReel = allReels.some((doc) => {
    const docPropertyId = doc?.fields?.propertyId?.stringValue || "";
    return docPropertyId !== propertyId && urlsFromReel(doc).includes(targetUrl);
  });
  if (referencedByOtherReel) {
    return json({ ok: true, deletedObjects: 0, retained: true }, 200, headers);
  }

  await env.REELS_BUCKET.delete([key]);
  return json({ ok: true, deletedObjects: 1 }, 200, headers);
}

async function recordEvent(request, env, headers) {
  const body = await parseJsonBody(request);
  const reelId = validId(body.reelId);
  const event = typeof body.event === "string" ? body.event.trim() : "";
  if (!Object.prototype.hasOwnProperty.call(counters, event)) throw httpError(400, "invalid_event");
  const token = await googleAccessToken(env);
  if (!(await firestoreExists(`reels/${reelId}`, env, token))) throw httpError(404, "reel_not_found");
  const ip = request.headers.get("cf-connecting-ip") || "guest";
  const window = Math.floor(Date.now() / (event === "view" ? 300000 : 30000));
  const dedupeId = await sha256(`${ip}:${reelId}:${event}:${window}`);
  if (await firestoreExists(`reel_event_dedup/${dedupeId}`, env, token)) return json({ ok: true, duplicate: true }, 200, headers);
  await firestoreSet(`reel_event_dedup/${dedupeId}`, {
    reelId: stringValue(reelId), event: stringValue(event),
    createdAt: timestampValue(new Date()), expiresAt: timestampValue(new Date(Date.now() + 86400000)),
  }, env, token);
  await incrementReel(reelId, counters[event], 1, env, token);
  return json({ ok: true }, 200, headers);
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
  const token = await googleAccessToken(env);
  await getActiveUserProfile(user.uid, env, token);
  if (!(await firestoreExists(`reels/${reelId}`, env, token))) throw httpError(404, "reel_not_found");
  const exists = await firestoreExists(path, env, token);
  if (exists) await firestoreDelete(path, env, token);
  else await firestoreSet(path, { userId: stringValue(user.uid), reelId: stringValue(reelId), createdAt: timestampValue(new Date()) }, env, token);
  await incrementReel(reelId, counter, exists ? -1 : 1, env, token);
  return json({ active: !exists }, 200, headers);
}

async function report(request, env, headers) {
  const user = await authenticatedUser(request, env);
  const body = await parseJsonBody(request);
  const reelId = validId(body.reelId);
  const path = `reel_reports/${user.uid}_${reelId}`;
  const token = await googleAccessToken(env);
  await getActiveUserProfile(user.uid, env, token);
  if (!(await firestoreExists(`reels/${reelId}`, env, token))) throw httpError(404, "reel_not_found");
  if (await firestoreExists(path, env, token)) return json({ ok: true, duplicate: true }, 200, headers);
  const reelTitle = typeof body.reelTitle === "string" ? body.reelTitle.trim().slice(0, 200) : "";
  const thumbnailUrl = typeof body.thumbnailUrl === "string" ? body.thumbnailUrl.trim().slice(0, 1000) : "";
  const reasonRaw = typeof body.reason === "string" ? body.reason.trim() : "";
  const reason = (reasonRaw || "سبب آخر").slice(0, 100);
  const details = typeof body.details === "string" ? body.details.trim().slice(0, 1000) : "";
  await firestoreSet(path, {
    userId: stringValue(user.uid), reelId: stringValue(reelId),
    reelTitle: stringValue(reelTitle),
    thumbnailUrl: stringValue(thumbnailUrl),
    reason: stringValue(reason),
    details: stringValue(details),
    status: stringValue("open"), createdAt: timestampValue(new Date()),
  }, env, token);
  await incrementReel(reelId, "reports", 1, env, token);
  return json({ ok: true }, 201, headers);
}

async function deleteReel(request, env, headers) {
  const user = await authenticatedUser(request, env);
  const token = await googleAccessToken(env);
  const profile = await getActiveUserProfile(user.uid, env, token);
  if (!profile.isAdmin) throw httpError(403, "admin_required");

  const body = await request.json();
  const reelId = validId(body.reelId);
  const reel = await firestoreGet(`reels/${reelId}`, env, token);
  if (!reel) throw httpError(404, "reel_not_found");

  const reelUrls = urlsFromReel(reel);
  const allReels = await firestoreQuery("reels", null, null, env, token);
  const referencedElsewhere = new Set(
    allReels
      .filter((document) => !document.name.endsWith(`/reels/${reelId}`))
      .flatMap(urlsFromReel),
  );
  const keys = [...new Set(reelUrls)]
    .filter((url) => !referencedElsewhere.has(url))
    .map((url) => r2Key(url, env))
    .filter(Boolean);
  if (keys.length) await env.REELS_BUCKET.delete(keys);

  for (const collection of ["reel_likes", "reel_saves", "reel_reports", "reel_event_dedup"]) {
    const documents = await firestoreQuery(collection, "reelId", reelId, env, token);
    await Promise.all(documents.map((document) => {
      const marker = `/documents/`;
      return firestoreDelete(document.name.split(marker)[1], env, token);
    }));
  }
  await firestoreDelete(`reels/${reelId}`, env, token);
  return json({ ok: true, deletedObjects: keys.length }, 200, headers);
}

async function authenticatedUser(request, env) {
  const authorization = request.headers.get("authorization") || "";
  if (!authorization.startsWith("Bearer ")) throw httpError(401, "authentication_required");
  const idToken = authorization.slice(7).trim();
  if (!idToken) throw httpError(401, "authentication_required");
  const response = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${env.FIREBASE_WEB_API_KEY}`, {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ idToken }),
  });
  if (!response.ok) throw httpError(401, "invalid_token");
  const payload = await response.json();
  const account = payload.users?.[0];
  const uid = account?.localId;
  if (!uid) throw httpError(401, "invalid_token");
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

async function checkPropertyUploadQuota(uid, incomingBytes, env, token) {
  const day = new Date().toISOString().slice(0, 10);
  const path = `property_video_upload_limits/${uid}_${day}`;
  const doc = await firestoreGet(path, env, token);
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
  return { path, uid, day, count, bytes, now };
}

async function recordPropertyUploadQuota(state, uploadedBytes, env, token) {
  await firestoreSet(state.path, {
    uid: stringValue(state.uid),
    day: stringValue(state.day),
    count: integerValue(state.count + 1),
    bytes: integerValue(state.bytes + uploadedBytes),
    lastUploadMs: integerValue(Date.now()),
    updatedAt: timestampValue(new Date()),
  }, env, token);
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
  const account = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT_JSON);
  if (account.project_id !== env.FIREBASE_PROJECT_ID) throw new Error("service_account_project_mismatch");
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = base64Url(JSON.stringify({ iss: account.client_email, scope: "https://www.googleapis.com/auth/datastore", aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600 }));
  const key = await crypto.subtle.importKey("pkcs8", pemBytes(account.private_key), { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claims}`));
  const assertion = `${header}.${claims}.${base64UrlBytes(new Uint8Array(signature))}`;
  const response = await fetch("https://oauth2.googleapis.com/token", { method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" }, body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }) });
  if (!response.ok) throw new Error("google_token_failed");
  const payload = await response.json();
  cachedGoogleToken = { value: payload.access_token, expiresAt: Date.now() + payload.expires_in * 1000 };
  return cachedGoogleToken.value;
}

const firestoreBase = (env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;
async function firestoreGet(path, env, token) { const r = await fetch(`${firestoreBase(env)}/${path}`, { headers: { authorization: `Bearer ${token}` } }); if (r.status === 404) return null; if (!r.ok) throw new Error("firestore_get_failed"); return r.json(); }
async function firestoreExists(path, env, token) { return (await firestoreGet(path, env, token)) !== null; }
async function firestoreSet(path, fields, env, token) { const r = await fetch(`${firestoreBase(env)}/${path}`, { method: "PATCH", headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, body: JSON.stringify({ fields }) }); if (!r.ok) throw new Error("firestore_set_failed"); }
async function firestoreDelete(path, env, token) { const r = await fetch(`${firestoreBase(env)}/${path}`, { method: "DELETE", headers: { authorization: `Bearer ${token}` } }); if (!r.ok && r.status !== 404) throw new Error("firestore_delete_failed"); }
async function firestoreQuery(collection, field, value, env, token) {
  const structuredQuery = { from: [{ collectionId: collection }] };
  if (field) structuredQuery.where = { fieldFilter: { field: { fieldPath: field }, op: "EQUAL", value: stringValue(value) } };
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
      writes: [{
        update: { name: document },
        updateMask: { fieldPaths: [] },
        updateTransforms: [
          { fieldPath: field, increment: { integerValue: String(amount) } },
          { fieldPath: "updatedAt", setToServerValue: "REQUEST_TIME" },
        ],
        currentDocument: { exists: true },
      }],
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

function safeExtension(name) { const value = name.split(".").pop().toLowerCase(); return ["mp4", "mov", "m4v", "webm"].includes(value) ? value : "mp4"; }
function validId(value) { const id = String(value || ""); if (!/^[A-Za-z0-9_-]{10,80}$/.test(id)) throw httpError(400, "invalid_reel"); return id; }
function validDocId(value, code = "invalid_id") { const id = String(value || "").trim(); if (!/^[A-Za-z0-9_-]{1,128}$/.test(id)) throw httpError(400, code); return id; }
function stringValue(value) { return { stringValue: String(value) }; }
function integerValue(value) { return { integerValue: String(Math.trunc(value)) }; }
function timestampValue(value) { return { timestampValue: value.toISOString() }; }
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
function httpError(status, message) { const error = new Error(message); error.status = status; return error; }
function corsHeaders(request) { return { "access-control-allow-origin": request.headers.get("origin") || "*", "access-control-allow-headers": "Authorization, Content-Type", "access-control-allow-methods": "GET, POST, OPTIONS", "vary": "Origin" }; }
function json(value, status, headers) { return new Response(JSON.stringify(value), { status, headers: { ...headers, "content-type": "application/json; charset=utf-8" } }); }
function base64Url(value) { return base64UrlBytes(new TextEncoder().encode(value)); }
function base64UrlBytes(bytes) { let text = ""; for (const byte of bytes) text += String.fromCharCode(byte); return btoa(text).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_"); }
function pemBytes(pem) { const raw = atob(pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "")); return Uint8Array.from(raw, (character) => character.charCodeAt(0)); }
async function sha256(value) { const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value)); return [...new Uint8Array(hash)].map((byte) => byte.toString(16).padStart(2, "0")).join(""); }
