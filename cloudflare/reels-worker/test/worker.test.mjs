import test from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync } from "node:crypto";
import worker, { resetWorkerCaches, isValidVideoSignature } from "../src/index.js";

const { privateKey } = generateKeyPairSync("rsa", {
  modulusLength: 2048,
  privateKeyEncoding: { type: "pkcs8", format: "pem" },
  publicKeyEncoding: { type: "spki", format: "pem" },
});

const VALID_MP4 = new Uint8Array([
  0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, // ftyp
  0x6d, 0x70, 0x34, 0x32, 0x00, 0x00, 0x00, 0x00,
]);

const VALID_WEBM = new Uint8Array([
  0x1a, 0x45, 0xdf, 0xa3, 0x9f, 0x42, 0x86, 0x81,
  0x01, 0x42, 0xf7, 0x81, 0x01,
]);

function makeHarness(initialDocs = {}, tokenMap = {}) {
  resetWorkerCaches();
  const docs = new Map(Object.entries(initialDocs));
  const r2 = new Map();

  const env = {
    FIREBASE_PROJECT_ID: "aqar-9f3f9",
    FIREBASE_WEB_API_KEY: "test-api-key",
    R2_PUBLIC_BASE_URL: "https://pub-test.r2.dev",
    FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({
      project_id: "aqar-9f3f9",
      client_email: "worker-test@aqar-9f3f9.iam.gserviceaccount.com",
      private_key: privateKey,
    }),
    REELS_BUCKET: {
      async put(key, body, opts) {
        r2.set(key, { bytes: body, opts });
      },
      async delete(keys) {
        for (const k of Array.isArray(keys) ? keys : [keys]) r2.delete(k);
      },
    },
  };

  const origFetch = globalThis.fetch;
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    if (u.startsWith("https://oauth2.googleapis.com/token")) {
      return new Response(JSON.stringify({ access_token: "mock-google-token", expires_in: 3600 }), { status: 200 });
    }
    if (u.startsWith("https://identitytoolkit.googleapis.com/v1/accounts:lookup")) {
      const { idToken } = JSON.parse(init.body || "{}");
      const account = tokenMap[idToken];
      if (!account) return new Response(JSON.stringify({ error: { message: "INVALID_ID_TOKEN" } }), { status: 400 });
      return new Response(JSON.stringify({ users: [account] }), { status: 200 });
    }
    const base = `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;
    if (u === `${base}:commit`) {
      const { writes = [] } = JSON.parse(init.body || "{}");
      for (const write of writes) {
        const docName = write.update?.name || write.transform?.document || "";
        const marker = "/documents/";
        const docPath = docName.includes(marker) ? docName.split(marker)[1] : docName;
        const exists = docs.has(docPath);
        if (write.currentDocument?.exists === true && !exists) {
          return new Response(JSON.stringify({ error: { code: 404, status: "NOT_FOUND" } }), { status: 404 });
        }
        const current = exists ? { ...docs.get(docPath) } : {};
        const transforms = write.updateTransforms || write.transform?.fieldTransforms || [];
        for (const t of transforms) {
          if (t.increment?.integerValue != null) {
            const prev = Number(current[t.fieldPath]?.integerValue || 0);
            current[t.fieldPath] = { integerValue: String(prev + Number(t.increment.integerValue)) };
          } else if (t.setToServerValue === "REQUEST_TIME") {
            current[t.fieldPath] = { timestampValue: new Date().toISOString() };
          }
        }
        docs.set(docPath, current);
      }
      return new Response(JSON.stringify({ writeResults: writes.map(() => ({})) }), { status: 200 });
    }
    if (u === `${base}:runQuery`) {
      const { structuredQuery } = JSON.parse(init.body || "{}");
      const col = structuredQuery.from[0].collectionId;
      const filter = structuredQuery.where?.fieldFilter;
      const rows = [];
      for (const [docPath, fields] of docs.entries()) {
        if (!docPath.startsWith(`${col}/`)) continue;
        if (filter) {
          const val = fields?.[filter.field.fieldPath]?.stringValue;
          if (val !== filter.value.stringValue) continue;
        }
        rows.push({
          document: {
            name: `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${docPath}`,
            fields,
          },
        });
      }
      return new Response(JSON.stringify(rows.length ? rows : [{}]), { status: 200 });
    }
    if (u.startsWith(`${base}/`)) {
      const docPath = u.slice(base.length + 1);
      const method = (init.method || "GET").toUpperCase();
      if (method === "GET") {
        if (!docs.has(docPath)) return new Response("not found", { status: 404 });
        return new Response(JSON.stringify({ name: docPath, fields: docs.get(docPath) }), { status: 200 });
      }
      if (method === "PATCH") {
        const body = JSON.parse(init.body || "{}");
        docs.set(docPath, body.fields || {});
        return new Response(JSON.stringify({ name: docPath, fields: body.fields || {} }), { status: 200 });
      }
      if (method === "DELETE") {
        docs.delete(docPath);
        return new Response("{}", { status: 200 });
      }
    }
    throw new Error(`Unexpected fetch: ${u}`);
  };

  return {
    env,
    docs,
    r2,
    restore: () => { globalThis.fetch = origFetch; },
  };
}

const TOKENS = {
  "tok-owner": { localId: "owner1", email: "owner1@test.iq", providerUserInfo: [{ providerId: "password" }] },
  "tok-other": { localId: "other2", email: "other2@test.iq", providerUserInfo: [{ providerId: "password" }] },
  "tok-admin": { localId: "admin1", email: "admin1@test.iq", providerUserInfo: [{ providerId: "password" }] },
  "tok-blocked": { localId: "blocked1", email: "blocked1@test.iq", providerUserInfo: [{ providerId: "password" }] },
  "tok-disabled": { localId: "disabled1", email: "dis@test.iq", disabled: true, providerUserInfo: [{ providerId: "password" }] },
  "tok-anon": { localId: "anon1", providerUserInfo: [] },
};

const BASE_DOCS = {
  "users/owner1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
  "users/other2": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
  "users/admin1": { isAdmin: { booleanValue: true }, isBlocked: { booleanValue: false } },
  "users/blocked1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: true } },
  "properties/prop_123": {
    userId: { stringValue: "owner1" },
    publisherUid: { stringValue: "owner1" },
  },
};

test("health endpoint returns 200", async () => {
  const h = makeHarness(BASE_DOCS, TOKENS);
  try {
    const res = await worker.fetch(new Request("https://worker.test/health"), h.env);
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), { ok: true, service: "aqar-reels-api" });
  } finally { h.restore(); }
});

test("video magic-bytes validation accepts MP4/WebM and rejects spoofed payload", () => {
  assert.equal(isValidVideoSignature(VALID_MP4, "video/mp4"), true);
  assert.equal(isValidVideoSignature(VALID_WEBM, "video/webm"), true);
  assert.equal(isValidVideoSignature(VALID_MP4, "video/webm"), false);
  assert.equal(isValidVideoSignature(new TextEncoder().encode("<html>not a video</html>"), "video/mp4"), false);
});

test("unauthenticated, anonymous, disabled, and blocked callers are rejected", async () => {
  const h = makeHarness(BASE_DOCS, TOKENS);
  try {
    const unauth = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123", {
      method: "POST", headers: { "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(unauth.status, 401);

    const anon = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-anon" }, body: VALID_MP4,
    }), h.env);
    assert.equal(anon.status, 403);
    assert.equal((await anon.json()).error, "registered_account_required");

    const dis = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-disabled" }, body: VALID_MP4,
    }), h.env);
    assert.equal(dis.status, 403);
    assert.equal((await dis.json()).error, "account_disabled");

    const blocked = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-blocked" }, body: VALID_MP4,
    }), h.env);
    assert.equal(blocked.status, 403);
    assert.equal((await blocked.json()).error, "account_blocked");
  } finally { h.restore(); }
});

test("non-admin cannot upload reel without property scope, but admin reel upload works", async () => {
  const h = makeHarness(BASE_DOCS, TOKENS);
  try {
    const nonAdmin = await worker.fetch(new Request("https://worker.test/upload?fileName=clip.mp4", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-owner" }, body: VALID_MP4,
    }), h.env);
    assert.equal(nonAdmin.status, 403);
    assert.equal((await nonAdmin.json()).error, "admin_required");

    const admin = await worker.fetch(new Request("https://worker.test/upload?fileName=clip.mp4", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-admin" }, body: VALID_MP4,
    }), h.env);
    assert.equal(admin.status, 201);
    const data = await admin.json();
    assert.ok(data.key.startsWith("reels/original/"));
    assert.ok(h.r2.has(data.key));
  } finally { h.restore(); }
});

test("property owner can upload video for owned property and non-owner/missing property are blocked", async () => {
  const h = makeHarness(BASE_DOCS, TOKENS);
  try {
    // Non-owner blocked
    const other = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123&fileName=v.mp4", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-other" }, body: VALID_MP4,
    }), h.env);
    assert.equal(other.status, 403);
    assert.equal((await other.json()).error, "property_ownership_required");

    // Missing property 404
    const missing = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_999&fileName=v.mp4", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-owner" }, body: VALID_MP4,
    }), h.env);
    assert.equal(missing.status, 404);

    // Owner succeeds
    const ok = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123&fileName=v.mp4", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-owner" }, body: VALID_MP4,
    }), h.env);
    assert.equal(ok.status, 201);
    const body = await ok.json();
    assert.ok(body.key.startsWith("properties/prop_123/owner1/"));
    assert.equal(body.scope, "property");
    assert.equal(body.propertyId, "prop_123");
    assert.ok(h.r2.has(body.key));

    // Cooldown triggers 429 on immediate second upload
    const rapid = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123&fileName=v2.mp4", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-owner" }, body: VALID_MP4,
    }), h.env);
    assert.equal(rapid.status, 429);
    assert.equal((await rapid.json()).error, "upload_rate_limited");
  } finally { h.restore(); }
});

test("property upload rejects spoofed bytes, bad mime type, oversized payloads, and exceeded daily quota", async () => {
  const day = new Date().toISOString().slice(0, 10);
  const h = makeHarness({
    ...BASE_DOCS,
    [`property_video_upload_limits/other2_${day}`]: {
      count: { integerValue: "5" },
      bytes: { integerValue: "1000" },
      lastUploadMs: { integerValue: String(Date.now() - 60000) },
    },
    "properties/prop_other": {
      userId: { stringValue: "other2" },
      publisherUid: { stringValue: "other2" },
    },
  }, TOKENS);
  try {
    const badMime = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123", {
      method: "POST", headers: { "content-type": "image/jpeg", authorization: "Bearer tok-owner" }, body: VALID_MP4,
    }), h.env);
    assert.equal(badMime.status, 400);
    assert.equal((await badMime.json()).error, "unsupported_video_type");

    const spoofed = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-owner" },
      body: new TextEncoder().encode("<html><script>alert(1)</script></html>"),
    }), h.env);
    assert.equal(spoofed.status, 400);
    assert.equal((await spoofed.json()).error, "invalid_video_content");

    const huge = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123", {
      method: "POST",
      headers: { "content-type": "video/mp4", "content-length": String(51 * 1024 * 1024), authorization: "Bearer tok-owner" },
      body: VALID_MP4,
    }), h.env);
    assert.equal(huge.status, 413);
    assert.equal((await huge.json()).error, "video_too_large");

    const quota = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_other", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-other" }, body: VALID_MP4,
    }), h.env);
    assert.equal(quota.status, 429);
    assert.equal((await quota.json()).error, "daily_upload_quota_exceeded");
  } finally { h.restore(); }
});

test("delete-property-video enforces ownership and prevents cross-property/cross-user deletion", async () => {
  const h = makeHarness(BASE_DOCS, TOKENS);
  try {
    const up = await worker.fetch(new Request("https://worker.test/upload?scope=property&propertyId=prop_123&fileName=v.mp4", {
      method: "POST", headers: { "content-type": "video/mp4", authorization: "Bearer tok-owner" }, body: VALID_MP4,
    }), h.env);
    const { publicUrl, key } = await up.json();
    assert.ok(h.r2.has(key));

    // Non-owner cannot delete
    const denyOther = await worker.fetch(new Request("https://worker.test/delete-property-video", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-other" },
      body: JSON.stringify({ propertyId: "prop_123", videoUrl: publicUrl }),
    }), h.env);
    assert.equal(denyOther.status, 403);
    assert.ok(h.r2.has(key));

    // Owner cannot delete an admin reel key via delete-property-video
    const denyCross = await worker.fetch(new Request("https://worker.test/delete-property-video", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-owner" },
      body: JSON.stringify({ propertyId: "prop_123", key: "reels/original/admin-secret.mp4" }),
    }), h.env);
    assert.equal(denyCross.status, 403);

    // Owner CAN delete their own property video
    const okDel = await worker.fetch(new Request("https://worker.test/delete-property-video", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-owner" },
      body: JSON.stringify({ propertyId: "prop_123", videoUrl: publicUrl }),
    }), h.env);
    assert.equal(okDel.status, 200);
    assert.equal((await okDel.json()).deletedObjects, 1);
    assert.equal(h.r2.has(key), false);
  } finally { h.restore(); }
});

test("P0-02 /event rejects non-existent reelId with 404 and creates ZERO ghost reels or dedup docs", async () => {
  const h = makeHarness({
    ...BASE_DOCS,
    "reels/reel_existing_001": { status: { stringValue: "published" }, views: { integerValue: "5" } },
  }, TOKENS);
  try {
    const beforeCount = h.docs.size;
    const ghostRes = await worker.fetch(new Request("https://worker.test/event", {
      method: "POST",
      headers: { "content-type": "application/json", "cf-connecting-ip": "1.2.3.4" },
      body: JSON.stringify({ reelId: "reel_nonexistent_999", event: "view" }),
    }), h.env);
    assert.equal(ghostRes.status, 404);
    assert.equal((await ghostRes.json()).error, "reel_not_found");
    assert.equal(h.docs.has("reels/reel_nonexistent_999"), false, "Ghost reel must NOT be created");
    assert.equal(h.docs.size, beforeCount, "Zero side-effect docs (including reel_event_dedup) may be created");

    // Malformed payloads & prototype-key event names must return 400 with zero writes
    for (const badBody of ["{not-json", JSON.stringify({ reelId: "short", event: "view" }), JSON.stringify({ reelId: "reel_existing_001", event: "toString" }), JSON.stringify({ reelId: "reel_existing_001", event: "invalidEvent" })]) {
      const badRes = await worker.fetch(new Request("https://worker.test/event", {
        method: "POST",
        headers: { "content-type": "application/json", "cf-connecting-ip": "1.2.3.4" },
        body: badBody,
      }), h.env);
      assert.equal(badRes.status, 400);
    }
    assert.equal(h.docs.size, beforeCount);

    // Legitimate guest /event for an existing reel succeeds and deduplicates repeat requests
    const okRes = await worker.fetch(new Request("https://worker.test/event", {
      method: "POST",
      headers: { "content-type": "application/json", "cf-connecting-ip": "1.2.3.4" },
      body: JSON.stringify({ reelId: "reel_existing_001", event: "view" }),
    }), h.env);
    assert.equal(okRes.status, 200);
    assert.equal((await okRes.json()).ok, true);
    assert.equal(h.docs.get("reels/reel_existing_001").views.integerValue, "6");

    const dupRes = await worker.fetch(new Request("https://worker.test/event", {
      method: "POST",
      headers: { "content-type": "application/json", "cf-connecting-ip": "1.2.3.4" },
      body: JSON.stringify({ reelId: "reel_existing_001", event: "view" }),
    }), h.env);
    assert.equal(dupRes.status, 200);
    assert.equal((await dupRes.json()).duplicate, true);
    assert.equal(h.docs.get("reels/reel_existing_001").views.integerValue, "6", "Duplicate event must not double-increment");
  } finally { h.restore(); }
});

test("P0-02 /interaction and /report reject missing reels (404) and blocked users (403) with zero side-effect writes", async () => {
  const h = makeHarness({
    ...BASE_DOCS,
    "reels/reel_existing_002": { status: { stringValue: "published" }, likes: { integerValue: "2" }, saves: { integerValue: "0" }, reports: { integerValue: "0" } },
  }, TOKENS);
  try {
    const beforeCount = h.docs.size;

    // Missing reel on /interaction -> 404, zero side effects
    const missLike = await worker.fetch(new Request("https://worker.test/interaction", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-owner" },
      body: JSON.stringify({ reelId: "reel_ghost_like_0001", type: "like" }),
    }), h.env);
    assert.equal(missLike.status, 404);
    assert.equal((await missLike.json()).error, "reel_not_found");
    assert.equal(h.docs.size, beforeCount);

    // Blocked user on /interaction -> 403, zero side effects
    const blockedLike = await worker.fetch(new Request("https://worker.test/interaction", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-blocked" },
      body: JSON.stringify({ reelId: "reel_existing_002", type: "like" }),
    }), h.env);
    assert.equal(blockedLike.status, 403);
    assert.equal((await blockedLike.json()).error, "account_blocked");
    assert.equal(h.docs.size, beforeCount);

    // Missing reel on /report -> 404, zero side effects
    const missReport = await worker.fetch(new Request("https://worker.test/report", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-owner" },
      body: JSON.stringify({ reelId: "reel_ghost_report_01", reason: "spam" }),
    }), h.env);
    assert.equal(missReport.status, 404);
    assert.equal((await missReport.json()).error, "reel_not_found");
    assert.equal(h.docs.size, beforeCount);

    // Blocked user on /report -> 403, zero side effects
    const blockedReport = await worker.fetch(new Request("https://worker.test/report", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-blocked" },
      body: JSON.stringify({ reelId: "reel_existing_002", reason: "spam" }),
    }), h.env);
    assert.equal(blockedReport.status, 403);
    assert.equal((await blockedReport.json()).error, "account_blocked");
    assert.equal(h.docs.size, beforeCount);

    // Legitimate /interaction toggle (like +1 then unlike -1)
    const likeOn = await worker.fetch(new Request("https://worker.test/interaction", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-owner" },
      body: JSON.stringify({ reelId: "reel_existing_002", type: "like" }),
    }), h.env);
    assert.equal(likeOn.status, 200);
    assert.equal((await likeOn.json()).active, true);
    assert.equal(h.docs.get("reels/reel_existing_002").likes.integerValue, "3");

    const likeOff = await worker.fetch(new Request("https://worker.test/interaction", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-owner" },
      body: JSON.stringify({ reelId: "reel_existing_002", type: "like" }),
    }), h.env);
    assert.equal(likeOff.status, 200);
    assert.equal((await likeOff.json()).active, false);
    assert.equal(h.docs.get("reels/reel_existing_002").likes.integerValue, "2");

    // Legitimate /report + dedup
    const rep1 = await worker.fetch(new Request("https://worker.test/report", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-owner" },
      body: JSON.stringify({ reelId: "reel_existing_002", reason: "محتوى مخالف", details: "تفاصيل" }),
    }), h.env);
    assert.equal(rep1.status, 201);
    assert.equal(h.docs.get("reels/reel_existing_002").reports.integerValue, "1");

    const repDup = await worker.fetch(new Request("https://worker.test/report", {
      method: "POST",
      headers: { "content-type": "application/json", authorization: "Bearer tok-owner" },
      body: JSON.stringify({ reelId: "reel_existing_002", reason: "محتوى مخالف" }),
    }), h.env);
    assert.equal(repDup.status, 200);
    assert.equal((await repDup.json()).duplicate, true);
    assert.equal(h.docs.get("reels/reel_existing_002").reports.integerValue, "1");
  } finally { h.restore(); }
});

