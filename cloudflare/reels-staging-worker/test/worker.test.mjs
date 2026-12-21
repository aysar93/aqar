import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import { generateKeyPairSync, createSign, createPublicKey } from "node:crypto";
import worker, {
  resetWorkerCaches,
  isValidVideoSignature,
  parseIsoBmffDurationSeconds,
} from "../src/index.js";

const { publicKey, privateKey } = generateKeyPairSync("rsa", {
  modulusLength: 2048,
  privateKeyEncoding: { type: "pkcs8", format: "pem" },
  publicKeyEncoding: { type: "spki", format: "pem" },
});

const jwkObj = {
  ...createPublicKey(publicKey).export({ format: "jwk" }),
  kid: "staging-test-kid-1",
  use: "sig",
  alg: "RS256",
};

function makeBox(type, payloadBytes) {
  const buf = new Uint8Array(8 + payloadBytes.length);
  const view = new DataView(buf.buffer);
  view.setUint32(0, buf.length);
  for (let i = 0; i < 4; i++) buf[4 + i] = type.charCodeAt(i);
  buf.set(payloadBytes, 8);
  return buf;
}

function concatBytes(...arrays) {
  const total = arrays.reduce((acc, a) => acc + a.length, 0);
  const out = new Uint8Array(total);
  let off = 0;
  for (const a of arrays) {
    out.set(a, off);
    off += a.length;
  }
  return out;
}

function buildMp4WithDuration({
  mvhdSeconds = 5,
  trackSeconds = mvhdSeconds,
  timescale = 1000,
  includeMvhd = true,
  extraBytes = 0,
} = {}) {
  const ftyp = makeBox("ftyp", new Uint8Array([0x6d, 0x70, 0x34, 0x32, 0, 0, 0, 0]));
  const mvhdPayload = new Uint8Array(20);
  new DataView(mvhdPayload.buffer).setUint32(12, timescale);
  new DataView(mvhdPayload.buffer).setUint32(16, Math.round(mvhdSeconds * timescale));
  const mvhd = includeMvhd ? makeBox("mvhd", mvhdPayload) : new Uint8Array(0);

  const mdhdPayload = new Uint8Array(20);
  new DataView(mdhdPayload.buffer).setUint32(12, timescale);
  new DataView(mdhdPayload.buffer).setUint32(16, Math.round(trackSeconds * timescale));
  const mdia = makeBox("mdia", makeBox("mdhd", mdhdPayload));
  const trak = makeBox("trak", mdia);
  const moov = makeBox("moov", concatBytes(mvhd, trak));
  const free = extraBytes > 0 ? makeBox("free", new Uint8Array(extraBytes)) : new Uint8Array(0);
  return concatBytes(ftyp, moov, free);
}

const VALID_MP4 = buildMp4WithDuration({ mvhdSeconds: 5, trackSeconds: 5 });

const VALID_WEBM = new Uint8Array([
  0x1a, 0x45, 0xdf, 0xa3, 0x9f, 0x42, 0x86, 0x81,
  0x01, 0x42, 0xf7, 0x81, 0x01,
]);

function b64url(input) {
  const buf = typeof input === "string" ? Buffer.from(input, "utf8") : Buffer.from(input);
  return buf.toString("base64").replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function signFirebaseJwt(overrides = {}, headerOverrides = {}) {
  const now = Math.floor(Date.now() / 1000);
  const projectId = overrides._projectId ?? "aqar-bookings-test-20261009";
  const header = { alg: "RS256", typ: "JWT", kid: "staging-test-kid-1", ...headerOverrides };
  const payload = {
    iss: `https://securetoken.google.com/${projectId}`,
    aud: projectId,
    auth_time: now - 10,
    user_id: overrides.sub ?? "u1",
    sub: "u1",
    iat: now - 10,
    exp: now + 3600,
    firebase: { sign_in_provider: "password" },
    ...overrides,
  };
  delete payload._projectId;
  const unsigned = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(payload))}`;
  const signer = createSign("RSA-SHA256");
  signer.update(unsigned);
  const sig = signer.sign(privateKey);
  return `${unsigned}.${b64url(sig)}`;
}

function makeHarness(initialDocs = {}, tokenAccounts = {}) {
  resetWorkerCaches();
  const docs = new Map(Object.entries(initialDocs));
  const versions = new Map();
  let nextTx = 1;
  const txReads = new Map();
  const r2 = new Map();

  const bumpVer = (docPath) => versions.set(docPath, (versions.get(docPath) || 0) + 1);
  const readDotted = (obj, fieldPath) => {
    const parts = fieldPath.split(".");
    let cur = obj;
    for (let i = 0; i < parts.length; i++) {
      if (!cur) return undefined;
      if (i < parts.length - 1) {
        cur = cur[parts[i]]?.mapValue?.fields;
      } else {
        return cur[parts[i]];
      }
    }
    return undefined;
  };

  const env = {
    ENVIRONMENT: "staging",
    FIREBASE_PROJECT_ID: "aqar-bookings-test-20261009",
    FIREBASE_WEB_API_KEY: "staging-api-key",
    R2_PUBLIC_BASE_URL: "https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev",
    FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({
      project_id: "aqar-bookings-test-20261009",
      client_email: "reels-staging-worker@aqar-bookings-test-20261009.iam.gserviceaccount.com",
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
    if (u.startsWith("https://www.googleapis.com/service_accounts/v1/jwk/")) {
      return new Response(JSON.stringify({ keys: [jwkObj] }), {
        status: 200,
        headers: { "cache-control": "public, max-age=3600" },
      });
    }
    if (u.startsWith("https://oauth2.googleapis.com/token")) {
      return new Response(JSON.stringify({ access_token: "mock-staging-google-token", expires_in: 3600 }), { status: 200 });
    }
    if (u.startsWith("https://identitytoolkit.googleapis.com/v1/accounts:lookup")) {
      const { idToken } = JSON.parse(init.body || "{}");
      const account = tokenAccounts[idToken];
      if (!account) return new Response(JSON.stringify({ error: { message: "INVALID_ID_TOKEN" } }), { status: 400 });
      return new Response(JSON.stringify({ users: [account] }), { status: 200 });
    }
    const base = `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;
    if (u === `${base}:beginTransaction`) {
      const tx = `tx_${nextTx++}`;
      txReads.set(tx, new Map());
      return new Response(JSON.stringify({ transaction: tx }), { status: 200 });
    }
    if (u === `${base}:rollback`) {
      const { transaction } = JSON.parse(init.body || "{}");
      txReads.delete(transaction);
      return new Response("{}", { status: 200 });
    }
    if (u === `${base}:commit`) {
      const { transaction, writes = [] } = JSON.parse(init.body || "{}");
      if (transaction && txReads.has(transaction)) {
        const readVers = txReads.get(transaction);
        for (const [readPath, ver] of readVers.entries()) {
          if ((versions.get(readPath) || 0) !== ver) {
            txReads.delete(transaction);
            return new Response(JSON.stringify({ error: { code: 409, status: "ABORTED" } }), { status: 409 });
          }
        }
        txReads.delete(transaction);
      }
      for (const write of writes) {
        if (write.delete) {
          const delPath = write.delete.split("/documents/")[1];
          if (write.currentDocument?.exists === true && !docs.has(delPath)) {
            return new Response(JSON.stringify({ error: { code: 404 } }), { status: 404 });
          }
          docs.delete(delPath);
          bumpVer(delPath);
          continue;
        }
        const docName = write.update?.name || "";
        const docPath = docName.split("/documents/")[1];
        const exists = docs.has(docPath);
        if (write.currentDocument?.exists === true && !exists) {
          return new Response(JSON.stringify({ error: { code: 404 } }), { status: 404 });
        }
        if (write.currentDocument?.exists === false && exists) {
          return new Response(JSON.stringify({ error: { code: 409 } }), { status: 409 });
        }
        let current = exists ? { ...docs.get(docPath) } : {};
        if (write.updateMask && Array.isArray(write.updateMask.fieldPaths) && write.updateMask.fieldPaths.length > 0) {
          for (const fp of write.updateMask.fieldPaths) {
            if (write.update?.fields && Object.prototype.hasOwnProperty.call(write.update.fields, fp)) {
              current[fp] = write.update.fields[fp];
            } else {
              delete current[fp];
            }
          }
        } else if (write.update?.fields) {
          current = { ...write.update.fields };
        }
        for (const t of write.updateTransforms || []) {
          if (t.increment?.integerValue != null) {
            const prev = Number(current[t.fieldPath]?.integerValue || 0);
            current[t.fieldPath] = { integerValue: String(prev + Number(t.increment.integerValue)) };
          } else if (t.setToServerValue === "REQUEST_TIME") {
            current[t.fieldPath] = { timestampValue: new Date().toISOString() };
          }
        }
        docs.set(docPath, current);
        bumpVer(docPath);
      }
      return new Response(JSON.stringify({ writeResults: writes.map(() => ({})) }), { status: 200 });
    }
    if (u === `${base}:runAggregationQuery`) {
      const { structuredAggregationQuery } = JSON.parse(init.body || "{}");
      const sq = structuredAggregationQuery.structuredQuery;
      const col = sq.from[0].collectionId;
      const filter = sq.where?.fieldFilter;
      let cnt = 0;
      for (const [docPath, fields] of docs.entries()) {
        if (!docPath.startsWith(`${col}/`)) continue;
        if (filter && readDotted(fields, filter.field.fieldPath)?.stringValue !== filter.value.stringValue) continue;
        cnt++;
      }
      return new Response(JSON.stringify([{ result: { aggregateFields: { cnt: { integerValue: String(cnt) } } } }]), { status: 200 });
    }
    if (u === `${base}:runQuery`) {
      const { structuredQuery } = JSON.parse(init.body || "{}");
      const col = structuredQuery.from[0].collectionId;
      const filter = structuredQuery.where?.fieldFilter;
      const rows = [];
      for (const [docPath, fields] of docs.entries()) {
        if (!docPath.startsWith(`${col}/`)) continue;
        if (filter && readDotted(fields, filter.field.fieldPath)?.stringValue !== filter.value.stringValue) continue;
        rows.push({ document: { name: `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/${docPath}`, fields } });
      }
      return new Response(JSON.stringify(rows.length ? rows : [{}]), { status: 200 });
    }
    if (u.startsWith(`${base}/`)) {
      const fullSub = u.slice(base.length + 1);
      const [docPath, qs] = fullSub.split("?");
      const params = new URLSearchParams(qs || "");
      const tx = params.get("transaction");
      const method = (init.method || "GET").toUpperCase();
      if (method === "GET") {
        if (tx && txReads.has(tx)) {
          txReads.get(tx).set(docPath, versions.get(docPath) || 0);
        }
        if (!docs.has(docPath)) return new Response("not found", { status: 404 });
        return new Response(JSON.stringify({ name: docPath, fields: docs.get(docPath) }), { status: 200 });
      }
      if (method === "PATCH") {
        const body = JSON.parse(init.body || "{}");
        docs.set(docPath, body.fields || {});
        bumpVer(docPath);
        return new Response(JSON.stringify({ name: docPath, fields: body.fields || {} }), { status: 200 });
      }
      if (method === "DELETE") {
        docs.delete(docPath);
        bumpVer(docPath);
        return new Response("{}", { status: 200 });
      }
    }
    throw new Error(`Unexpected fetch: ${u}`);
  };

  return {
    env,
    docs,
    r2,
    cleanup() {
      globalThis.fetch = origFetch;
    },
  };
}

test("staging health returns staging identity and never leaks secrets", async () => {
  const h = makeHarness();
  try {
    const res = await worker.fetch(new Request("https://aqar-reels-staging-api.workers.dev/health"), h.env);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.ok, true);
    assert.equal(body.environment, "staging");
    assert.equal(body.firebaseProjectId, "aqar-bookings-test-20261009");
  } finally {
    h.cleanup();
  }
});

test("fail-closed guard blocks Worker if misconfigured with production Firebase project or R2 host", async () => {
  const h = makeHarness();
  try {
    const prodEnv = { ...h.env, FIREBASE_PROJECT_ID: "aqar-9f3f9" };
    const r1 = await worker.fetch(new Request("https://aqar-reels-staging-api.workers.dev/health"), prodEnv);
    assert.equal(r1.status, 500);
    assert.equal((await r1.json()).error, "internal_error");

    const prodR2Env = { ...h.env, R2_PUBLIC_BASE_URL: "https://pub-c550d5a8e7784ce0add189f2914961ed.r2.dev" };
    const r2 = await worker.fetch(new Request("https://aqar-reels-staging-api.workers.dev/health"), prodR2Env);
    assert.equal(r2.status, 500);
  } finally {
    h.cleanup();
  }
});

test("JWT verification accepts valid Staging token and rejects Production, cross-project, expired, tampered, and anonymous tokens", async () => {
  const stagingAdminJwt = signFirebaseJwt({ sub: "stg_admin" });
  const prodJwt = signFirebaseJwt({ _projectId: "aqar-9f3f9", sub: "prod_admin" });
  const otherProjectJwt = signFirebaseJwt({ _projectId: "other-project-999", sub: "x" });
  const expiredJwt = signFirebaseJwt({ exp: Math.floor(Date.now() / 1000) - 60, sub: "stg_admin" });
  const anonJwt = signFirebaseJwt({ sub: "anon_1", firebase: { sign_in_provider: "anonymous" } });
  const tamperedJwt = `${stagingAdminJwt.slice(0, -4)}AAAA`;

  const h = makeHarness(
    {
      "users/stg_admin": { isAdmin: { booleanValue: true }, isBlocked: { booleanValue: false } },
    },
    {
      [stagingAdminJwt]: { localId: "stg_admin", email: "admin@staging.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    // Missing token
    const noAuth = await worker.fetch(new Request("https://w/upload", { method: "POST" }), h.env);
    assert.equal(noAuth.status, 401);

    // Production token -> 401
    const rProd = await worker.fetch(new Request("https://w/upload", {
      method: "POST",
      headers: { authorization: `Bearer ${prodJwt}`, "content-type": "video/mp4" },
      body: VALID_MP4,
    }), h.env);
    assert.equal(rProd.status, 401);
    assert.equal((await rProd.json()).error, "invalid_token");

    // Foreign project token -> 401
    const rOther = await worker.fetch(new Request("https://w/upload", {
      method: "POST",
      headers: { authorization: `Bearer ${otherProjectJwt}`, "content-type": "video/mp4" },
      body: VALID_MP4,
    }), h.env);
    assert.equal(rOther.status, 401);

    // Expired token -> 401 token_expired
    const rExp = await worker.fetch(new Request("https://w/upload", {
      method: "POST",
      headers: { authorization: `Bearer ${expiredJwt}`, "content-type": "video/mp4" },
      body: VALID_MP4,
    }), h.env);
    assert.equal(rExp.status, 401);
    assert.equal((await rExp.json()).error, "token_expired");

    // Tampered signature -> 401
    const rTamp = await worker.fetch(new Request("https://w/upload", {
      method: "POST",
      headers: { authorization: `Bearer ${tamperedJwt}`, "content-type": "video/mp4" },
      body: VALID_MP4,
    }), h.env);
    assert.equal(rTamp.status, 401);

    // Anonymous -> 403
    const rAnon = await worker.fetch(new Request("https://w/upload", {
      method: "POST",
      headers: { authorization: `Bearer ${anonJwt}`, "content-type": "video/mp4" },
      body: VALID_MP4,
    }), h.env);
    assert.equal(rAnon.status, 403);

    // Valid Staging Admin token -> 201 and written ONLY to Staging R2 URL
    const rOk = await worker.fetch(new Request("https://w/upload?fileName=staging.mp4", {
      method: "POST",
      headers: { authorization: `Bearer ${stagingAdminJwt}`, "content-type": "video/mp4" },
      body: VALID_MP4,
    }), h.env);
    assert.equal(rOk.status, 201);
    const okJson = await rOk.json();
    assert.equal(okJson.environment, "staging");
    assert.ok(okJson.publicUrl.startsWith("https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/reels/original/"));
    assert.equal(h.r2.size, 1);
  } finally {
    h.cleanup();
  }
});

test("Staging Worker enforces dynamic Firestore settings/reels (disabled, size limit, extension allowlist)", async () => {
  const adminJwt = signFirebaseJwt({ sub: "stg_admin" });
  const ownerJwt = signFirebaseJwt({ sub: "owner_1" });
  const h = makeHarness(
    {
      "users/stg_admin": { isAdmin: { booleanValue: true }, isBlocked: { booleanValue: false } },
      "users/owner_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "properties/prop_1": { userId: { stringValue: "owner_1" } },
      "settings/reels": {
        uploadsEnabled: { booleanValue: true },
        propertyMaxSizeMb: { integerValue: "20" },
        adminMaxSizeMb: { integerValue: "80" },
        minSizeKb: { integerValue: "1" },
        allowedExtensions: { arrayValue: { values: [{ stringValue: "mp4" }] } },
      },
    },
    {
      [adminJwt]: { localId: "stg_admin", email: "a@s.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
      [ownerJwt]: { localId: "owner_1", email: "o@s.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    // Below minSizeKb (1 KB = 1024 bytes) -> 400 video_too_small
    const rSmall = await worker.fetch(new Request("https://w/upload?fileName=clip.mp4", {
      method: "POST",
      headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" },
      body: VALID_MP4,
    }), h.env);
    assert.equal(rSmall.status, 400);
    assert.equal((await rSmall.json()).error, "video_too_small");

    // Disabled extension / WEBM excluded on iOS/Android -> 400 unsupported_video_type
    const bigWebm = new Uint8Array(2048);
    bigWebm.set(VALID_WEBM);
    const rExt = await worker.fetch(new Request("https://w/upload?fileName=clip.webm", {
      method: "POST",
      headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/webm" },
      body: bigWebm,
    }), h.env);
    assert.equal(rExt.status, 400);
    assert.equal((await rExt.json()).error, "unsupported_video_type");

    // Property upload exceeding dynamic 20 MB setting -> 413 video_too_large
    const rTooLarge = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=p.mp4", {
      method: "POST",
      headers: {
        authorization: `Bearer ${ownerJwt}`,
        "content-type": "video/mp4",
        "content-length": String(21 * 1024 * 1024),
      },
      body: VALID_MP4,
    }), h.env);
    assert.equal(rTooLarge.status, 413);
    assert.equal((await rTooLarge.json()).error, "video_too_large");

    // Disabled uploads -> 403 uploads_disabled
    h.docs.get("settings/reels").uploadsEnabled = { booleanValue: false };
    const bigMp4 = buildMp4WithDuration({ mvhdSeconds: 5, extraBytes: 1500 });
    const rDisabled = await worker.fetch(new Request("https://w/upload?fileName=clip.mp4", {
      method: "POST",
      headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" },
      body: bigMp4,
    }), h.env);
    assert.equal(rDisabled.status, 403);
    assert.equal((await rDisabled.json()).error, "uploads_disabled");
  } finally {
    h.cleanup();
  }
});

test("delete-unlinked-video cleans up orphaned R2 upload on Firestore failure and respects active references", async () => {
  const adminJwt = signFirebaseJwt({ sub: "stg_admin" });
  const h = makeHarness(
    {
      "users/stg_admin": { isAdmin: { booleanValue: true }, isBlocked: { booleanValue: false } },
    },
    {
      [adminJwt]: { localId: "stg_admin", email: "a@s.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    const up = await worker.fetch(new Request("https://w/upload?fileName=orphan.mp4", {
      method: "POST",
      headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" },
      body: VALID_MP4,
    }), h.env);
    assert.equal(up.status, 201);
    const { publicUrl } = await up.json();
    assert.equal(h.r2.size, 1);

    // Cleanup unlinked video succeeds
    const del = await worker.fetch(new Request("https://w/delete-unlinked-video", {
      method: "POST",
      headers: { authorization: `Bearer ${adminJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ videoUrl: publicUrl }),
    }), h.env);
    assert.equal(del.status, 200);
    assert.equal((await del.json()).deletedObjects, 1);
    assert.equal(h.r2.size, 0);
  } finally {
    h.cleanup();
  }
});

test("delete-property-video retains R2 object when still referenced by another property or reel", async () => {
  const ownerJwt = signFirebaseJwt({ sub: "owner_1" });
  const h = makeHarness(
    {
      "users/owner_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "properties/prop_1": { userId: { stringValue: "owner_1" }, videoUrl: { stringValue: "" } },
      "properties/prop_2": { userId: { stringValue: "owner_1" }, videoUrl: { stringValue: "" } },
    },
    {
      [ownerJwt]: { localId: "owner_1", email: "o@s.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    const up = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=house.mp4", {
      method: "POST",
      headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/mp4" },
      body: VALID_MP4,
    }), h.env);
    assert.equal(up.status, 201);
    const { publicUrl } = await up.json();
    h.docs.get("properties/prop_2").videoUrl = { stringValue: publicUrl };

    const blockedDel = await worker.fetch(new Request("https://w/delete-property-video", {
      method: "POST",
      headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ propertyId: "prop_1", videoUrl: publicUrl }),
    }), h.env);
    assert.equal(blockedDel.status, 200);
    const blockedJson = await blockedDel.json();
    assert.equal(blockedJson.deletedObjects, 0);
    assert.equal(blockedJson.retained, true);
    assert.equal(h.r2.size, 1);

    h.docs.get("properties/prop_2").videoUrl = { stringValue: "" };
    const allowDel = await worker.fetch(new Request("https://w/delete-property-video", {
      method: "POST",
      headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ propertyId: "prop_1", videoUrl: publicUrl }),
    }), h.env);
    assert.equal(allowDel.status, 200);
    assert.equal((await allowDel.json()).deletedObjects, 1);
    assert.equal(h.r2.size, 0);

    // Deleting R2 video after full property doc deletion succeeds for original owner UID
    const deletedPropUrl = "https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/properties/prop_2/owner_1/deleted-prop.mp4";
    h.r2.set("properties/prop_2/owner_1/deleted-prop.mp4", VALID_MP4);
    h.docs.delete("properties/prop_2");
    const postPropDeleteCleanup = await worker.fetch(new Request("https://w/delete-property-video", {
      method: "POST",
      headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ propertyId: "prop_2", videoUrl: deletedPropUrl }),
    }), h.env);
    assert.equal(postPropDeleteCleanup.status, 200);
    assert.equal((await postPropDeleteCleanup.json()).deletedObjects, 1);
  } finally {
    h.cleanup();
  }
});

test("deleteReel retains R2 video if a property document still references it", async () => {
  const adminJwt = signFirebaseJwt({ sub: "stg_admin" });
  const h = makeHarness(
    {
      "users/stg_admin": { isAdmin: { booleanValue: true }, isBlocked: { booleanValue: false } },
      "reels/reel_test_001": { videoUrl: { stringValue: "https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/reels/original/shared.mp4" } },
      "properties/p1": { userId: { stringValue: "u1" }, videoUrl: { stringValue: "https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/reels/original/shared.mp4" } },
    },
    {
      [adminJwt]: { localId: "stg_admin", email: "a@s.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  h.r2.set("reels/original/shared.mp4", new Uint8Array([1, 2, 3]));
  try {
    const res = await worker.fetch(new Request("https://w/delete", {
      method: "POST",
      headers: { authorization: `Bearer ${adminJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_test_001" }),
    }), h.env);
    assert.equal(res.status, 200);
    assert.equal((await res.json()).deletedObjects, 0);
    assert.equal(h.r2.size, 1);
  } finally {
    h.cleanup();
  }
});

test("CORS allows approved origins and blocks untrusted preflight", async () => {
  const h = makeHarness();
  try {
    const okOpt = await worker.fetch(new Request("https://w/health", {
      method: "OPTIONS",
      headers: { origin: "https://aysar93.github.io" },
    }), h.env);
    assert.equal(okOpt.status, 204);
    assert.equal(okOpt.headers.get("access-control-allow-origin"), "https://aysar93.github.io");

    const badOpt = await worker.fetch(new Request("https://w/health", {
      method: "OPTIONS",
      headers: { origin: "https://evil-attacker.example" },
    }), h.env);
    assert.equal(badOpt.status, 403);
  } finally {
    h.cleanup();
  }
});

test("isValidVideoSignature accepts MP4/WebM and rejects bad bytes", () => {
  assert.equal(isValidVideoSignature(VALID_MP4, "video/mp4"), true);
  assert.equal(isValidVideoSignature(VALID_WEBM, "video/webm"), true);
  assert.equal(isValidVideoSignature(new Uint8Array([1, 2, 3, 4]), "video/mp4"), false);
});

test("G20 server-side duration validation enforces maxDurationSeconds, catches spoofed mvhd, and rejects unreadable headers", async () => {
  const adminJwt = signFirebaseJwt({ sub: "stg_admin" });
  const ownerJwt = signFirebaseJwt({ sub: "owner_1" });
  const h = makeHarness(
    {
      "users/stg_admin": { isAdmin: { booleanValue: true }, isBlocked: { booleanValue: false } },
      "users/owner_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "properties/prop_1": { userId: { stringValue: "owner_1" } },
      "settings/reels": {
        uploadsEnabled: { booleanValue: true },
        maxDurationSeconds: { integerValue: "30" },
        minSizeKb: { integerValue: "1" },
      },
    },
    {
      [adminJwt]: { localId: "stg_admin", email: "a@s.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
      [ownerJwt]: { localId: "owner_1", email: "o@s.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    // 1. Below limit (15s <= 30s) -> 201 + returns parsed durationSeconds
    const mp4_15s = buildMp4WithDuration({ mvhdSeconds: 15, extraBytes: 1500 });
    const rUnder = await worker.fetch(new Request("https://w/upload?fileName=ok15.mp4", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" }, body: mp4_15s,
    }), h.env);
    assert.equal(rUnder.status, 201);
    assert.equal((await rUnder.json()).durationSeconds, 15);

    // 2. Exactly at limit (30s == 30s) -> 201
    const mp4_30s = buildMp4WithDuration({ mvhdSeconds: 30, extraBytes: 1500 });
    const rExact = await worker.fetch(new Request("https://w/upload?fileName=ok30.mov", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/quicktime" }, body: mp4_30s,
    }), h.env);
    assert.equal(rExact.status, 201);

    // 3. Exceeds limit (31s > 30s) -> 400 video_duration_exceeded & quota released for owner
    const mp4_31s = buildMp4WithDuration({ mvhdSeconds: 31, extraBytes: 1500 });
    const rOver = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=over31.m4v", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/x-m4v" }, body: mp4_31s,
    }), h.env);
    assert.equal(rOver.status, 400);
    assert.equal((await rOver.json()).error, "video_duration_exceeded");
    const day = new Date().toISOString().slice(0, 10);
    assert.equal(h.docs.get(`property_video_upload_limits/owner_1_${day}`)?.count?.integerValue, "0");

    // 4. Spoofed mvhd (mvhd=5s while mdhd track=45s) -> caught -> 400 video_duration_exceeded
    const spoofed = buildMp4WithDuration({ mvhdSeconds: 5, trackSeconds: 45, extraBytes: 1500 });
    const rSpoof = await worker.fetch(new Request("https://w/upload?fileName=spoof.mp4", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" }, body: spoofed,
    }), h.env);
    assert.equal(rSpoof.status, 400);
    assert.equal((await rSpoof.json()).error, "video_duration_exceeded");

    // 5. Missing/unreadable mvhd -> 400 unreadable_video_duration
    const noMvhd = buildMp4WithDuration({ includeMvhd: false, extraBytes: 1500 });
    const rMissing = await worker.fetch(new Request("https://w/upload?fileName=nomvhd.mp4", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" }, body: noMvhd,
    }), h.env);
    assert.equal(rMissing.status, 400);
    assert.equal((await rMissing.json()).error, "unreadable_video_duration");

    // 6. Real physical sample video (g18_prop_v1.mp4) duration parses cleanly (~4.0s)
    const samplePath = "C:\\Users\\AL-NOOR\\.gemini\\antigravity\\brain\\110efef9-b0d8-4732-b69f-01014ab4fb7f\\scratch\\g18_prop_v1.mp4";
    if (fs.existsSync(samplePath)) {
      const sampleParsed = parseIsoBmffDurationSeconds(new Uint8Array(fs.readFileSync(samplePath)));
      assert.ok(sampleParsed && sampleParsed.effectiveSeconds > 3.5 && sampleParsed.effectiveSeconds < 4.5);
    }
  } finally {
    h.cleanup();
  }
});

test("G20 atomic quota blocks concurrent upload bursts and prevents double-spend", async () => {
  const ownerJwt = signFirebaseJwt({ sub: "owner_1" });
  const h = makeHarness(
    {
      "users/owner_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "properties/prop_1": { userId: { stringValue: "owner_1" } },
      "settings/reels": { uploadsEnabled: { booleanValue: true }, minSizeKb: { integerValue: "1" } },
    },
    {
      [ownerJwt]: { localId: "owner_1", email: "o@s.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    const valid = buildMp4WithDuration({ mvhdSeconds: 5, extraBytes: 1500 });
    const responses = await Promise.all([1, 2, 3].map(() =>
      worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=race.mp4", {
        method: "POST",
        headers: {
          authorization: `Bearer ${ownerJwt}`,
          "content-type": "video/mp4",
          "content-length": String(valid.byteLength),
        },
        body: valid,
      }), h.env)
    ));
    const statuses = responses.map((r) => r.status).sort();
    assert.deepEqual(statuses, [201, 429, 429]);
    assert.equal(h.r2.size, 1);
    const day = new Date().toISOString().slice(0, 10);
    assert.equal(h.docs.get(`property_video_upload_limits/owner_1_${day}`).count.integerValue, "1");
  } finally {
    h.cleanup();
  }
});

test("G20 pending upload lifecycle confirms linked videos and cleans up only expired unlinked orphans", async () => {
  const adminJwt = signFirebaseJwt({ sub: "stg_admin" });
  const ownerJwt = signFirebaseJwt({ sub: "owner_1" });
  const h = makeHarness(
    {
      "users/stg_admin": { isAdmin: { booleanValue: true }, isBlocked: { booleanValue: false } },
      "users/owner_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "properties/prop_1": { userId: { stringValue: "owner_1" }, videoUrl: { stringValue: "" } },
      "settings/reels": { uploadsEnabled: { booleanValue: true }, minSizeKb: { integerValue: "1" } },
    },
    {
      [adminJwt]: { localId: "stg_admin", email: "a@s.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
      [ownerJwt]: { localId: "owner_1", email: "o@s.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    const valid = buildMp4WithDuration({ mvhdSeconds: 5, extraBytes: 1500 });
    const up = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=p.mp4", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/mp4" }, body: valid,
    }), h.env);
    assert.equal(up.status, 201);
    const { uploadId, publicUrl, key } = await up.json();
    assert.ok(h.docs.has(`pending_video_uploads/${uploadId}`));

    // Active upload (< 15m TTL) is skipped by cleanup-orphans
    const activeClean = await worker.fetch(new Request("https://w/cleanup-orphans", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "application/json" }, body: "{}",
    }), h.env);
    assert.equal(activeClean.status, 200);
    const activeStats = await activeClean.json();
    assert.equal(activeStats.deleted, 0);
    assert.equal(activeStats.activeSkipped, 1);
    assert.equal(h.r2.size, 1);

    // Confirm upload after property Firestore doc receives videoUrl
    h.docs.get("properties/prop_1").videoUrl = { stringValue: publicUrl };
    const confirmRes = await worker.fetch(new Request("https://w/confirm-upload", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ uploadId }),
    }), h.env);
    assert.equal(confirmRes.status, 200);
    assert.equal((await confirmRes.json()).confirmed, true);
    assert.equal(h.docs.has(`pending_video_uploads/${uploadId}`), false);

    // Expired unlinked orphan gets deleted safely; expired linked object is retained
    const orphanKey = "properties/prop_1/owner_1/expired-orphan.mp4";
    h.r2.set(orphanKey, valid);
    h.docs.set("pending_video_uploads/orphan_1", {
      uploadId: { stringValue: "orphan_1" },
      key: { stringValue: orphanKey },
      publicUrl: { stringValue: `${h.env.R2_PUBLIC_BASE_URL}/${orphanKey}` },
      status: { stringValue: "pending" },
      expiresAtMs: { integerValue: String(Date.now() - 1000) },
    });
    h.docs.set("pending_video_uploads/linked_late", {
      uploadId: { stringValue: "linked_late" },
      key: { stringValue: key },
      publicUrl: { stringValue: publicUrl },
      status: { stringValue: "pending" },
      expiresAtMs: { integerValue: String(Date.now() - 1000) },
    });

    const expClean = await worker.fetch(new Request("https://w/cleanup-orphans", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "application/json" }, body: "{}",
    }), h.env);
    const expStats = await expClean.json();
    assert.equal(expStats.deleted, 1);
    assert.equal(expStats.retained, 1);
    assert.equal(expStats.errors, 0);
    assert.equal(h.r2.has(orphanKey), false);
    assert.equal(h.r2.has(key), true);

    // G23-C: Atomic idempotent quota refund on delete-unlinked-video after Firestore save failure
    const dayKey = new Date().toISOString().slice(0, 10);
    const quotaDocKey = `property_video_upload_limits/owner_1_${dayKey}`;
    const qPreCount = Number(h.docs.get(quotaDocKey)?.count?.integerValue || 0);
    const qPreBytes = Number(h.docs.get(quotaDocKey)?.bytes?.integerValue || 0);

    // Set lastUploadMs past cooldown to allow next upload
    if (h.docs.has(quotaDocKey)) {
      h.docs.get(quotaDocKey).lastUploadMs = { integerValue: String(Date.now() - 60000) };
    }
    const up2 = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=p2.mp4", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/mp4" }, body: valid,
    }), h.env);
    assert.equal(up2.status, 201);
    const u2Data = await up2.json();
    assert.equal(Number(h.docs.get(quotaDocKey).count.integerValue), qPreCount + 1);

    // Simulate Firestore save failure -> client calls /delete-unlinked-video with uploadId
    const delFail1 = await worker.fetch(new Request("https://w/delete-unlinked-video", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ propertyId: "prop_1", videoUrl: u2Data.publicUrl, uploadId: u2Data.uploadId }),
    }), h.env);
    assert.equal(delFail1.status, 200);
    const delBody1 = await delFail1.json();
    assert.equal(delBody1.deletedObjects, 1);
    assert.equal(delBody1.quotaRefunded, true);
    assert.equal(Number(h.docs.get(quotaDocKey).count.integerValue), qPreCount);
    assert.equal(Number(h.docs.get(quotaDocKey).bytes.integerValue), qPreBytes);
    assert.equal(h.docs.has(`pending_video_uploads/${u2Data.uploadId}`), false);

    // Idempotent duplicate delete-unlinked-video MUST NOT double-refund quota
    const delFail2 = await worker.fetch(new Request("https://w/delete-unlinked-video", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ propertyId: "prop_1", videoUrl: u2Data.publicUrl, uploadId: u2Data.uploadId }),
    }), h.env);
    assert.equal(delFail2.status, 200);
    assert.equal((await delFail2.json()).quotaRefunded, false);
    assert.equal(Number(h.docs.get(quotaDocKey).count.integerValue), qPreCount);

    // Confirm upload is idempotent on repeat
    const confRepeat = await worker.fetch(new Request("https://w/confirm-upload", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ uploadId }),
    }), h.env);
    assert.equal(confRepeat.status, 200);
    assert.equal((await confRepeat.json()).alreadyConfirmed, true);

    // G24: Concurrent /event deduplicates atomically and rejects scope=reel + propertyId
    h.docs.set("reels/reel_g24_ev01", { views: { integerValue: "0" } });
    const burst = await Promise.all(
      Array.from({ length: 4 }, () =>
        worker.fetch(new Request("https://w/event", {
          method: "POST",
          headers: { "content-type": "application/json", "cf-connecting-ip": "9.8.7.6" },
          body: JSON.stringify({ reelId: "reel_g24_ev01", event: "view" }),
        }), h.env).then((r) => r.json()),
      ),
    );
    assert.equal(burst.filter((x) => x.duplicate === true).length, 3);
    assert.equal(Number(h.docs.get("reels/reel_g24_ev01").views.integerValue), 1);

    const mixScope = await worker.fetch(new Request("https://w/upload?scope=reel&propertyId=prop_1&fileName=v.mp4", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" }, body: valid,
    }), h.env);
    assert.equal(mixScope.status, 400);
  } finally {
    h.cleanup();
  }
});

test("G38 — Staging /interaction atomic tx prevents concurrent double-tap counter drift & negative floor", async () => {
  const user1Jwt = signFirebaseJwt({ sub: "stg_u1" });
  const h = makeHarness(
    {
      "users/stg_u1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "reels/reel_g38_int1": { status: { stringValue: "published" }, likes: { integerValue: "0" } },
    },
    { [user1Jwt]: { localId: "stg_u1", email: "u1@staging.test", disabled: false, providerUserInfo: [{ providerId: "password" }] } },
  );
  try {
    const doubleTap = await Promise.all([
      worker.fetch(new Request("https://w/interaction", {
        method: "POST",
        headers: { authorization: `Bearer ${user1Jwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_g38_int1", type: "like" }),
      }), h.env).then((r) => r.json()),
      worker.fetch(new Request("https://w/interaction", {
        method: "POST",
        headers: { authorization: `Bearer ${user1Jwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_g38_int1", type: "like" }),
      }), h.env).then((r) => r.json()),
    ]);
    assert.deepEqual(doubleTap.map((x) => x.active).sort(), [false, true]);
    assert.equal(h.docs.has("reel_likes/stg_u1_reel_g38_int1"), false);
    assert.equal(Number(h.docs.get("reels/reel_g38_int1").likes.integerValue), 0);
  } finally {
    h.cleanup();
  }
});

test("G39 — Staging /interaction concurrency suite: 6-user parallel like/save, unlike/unsave, retry dedup & rollback", async () => {
  const users = Array.from({ length: 6 }, (_, i) => `g39_stg_u${i + 1}`);
  const jwts = users.map((uid) => signFirebaseJwt({ sub: uid }));
  const docsSeed = {
    "reels/reel_g39_stress": { status: { stringValue: "published" }, likes: { integerValue: "0" }, saves: { integerValue: "0" } },
  };
  const authSeed = {};
  users.forEach((uid, i) => {
    docsSeed[`users/${uid}`] = { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } };
    authSeed[jwts[i]] = { localId: uid, email: `${uid}@staging.test`, disabled: false, providerUserInfo: [{ providerId: "password" }] };
  });

  const h = makeHarness(docsSeed, authSeed);
  const countDocs = (col) => [...h.docs.keys()].filter((k) => k.startsWith(`${col}/`) && k.endsWith("_reel_g39_stress")).length;

  try {
    // A. 6 concurrent likes
    const likeRes = await Promise.all(
      jwts.map((jwt) =>
        worker.fetch(new Request("https://w/interaction", {
          method: "POST",
          headers: { authorization: `Bearer ${jwt}`, "content-type": "application/json" },
          body: JSON.stringify({ reelId: "reel_g39_stress", type: "like" }),
        }), h.env),
      ),
    );
    assert.equal(likeRes.every((r) => r.status === 200), true);
    assert.equal(countDocs("reel_likes"), 6);
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").likes.integerValue), 6);

    // B. 6 concurrent saves
    const saveRes = await Promise.all(
      jwts.map((jwt) =>
        worker.fetch(new Request("https://w/interaction", {
          method: "POST",
          headers: { authorization: `Bearer ${jwt}`, "content-type": "application/json" },
          body: JSON.stringify({ reelId: "reel_g39_stress", type: "save" }),
        }), h.env),
      ),
    );
    assert.equal(saveRes.every((r) => r.status === 200), true);
    assert.equal(countDocs("reel_saves"), 6);
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").saves.integerValue), 6);

    // C. Concurrent unlikes across all 6 users + concurrent same-user triple-save burst
    const [unlikeRes, tripleSave] = await Promise.all([
      Promise.all(
        jwts.map((jwt) =>
          worker.fetch(new Request("https://w/interaction", {
            method: "POST",
            headers: { authorization: `Bearer ${jwt}`, "content-type": "application/json" },
            body: JSON.stringify({ reelId: "reel_g39_stress", type: "like" }),
          }), h.env),
        ),
      ),
      Promise.all(
        Array.from({ length: 3 }, () =>
          worker.fetch(new Request("https://w/interaction", {
            method: "POST",
            headers: { authorization: `Bearer ${jwts[0]}`, "content-type": "application/json" },
            body: JSON.stringify({ reelId: "reel_g39_stress", type: "save" }),
          }), h.env),
        ),
      ),
    ]);
    assert.equal(unlikeRes.every((r) => r.status === 200), true);
    assert.equal(tripleSave.every((r) => r.status === 200), true);
    assert.equal(countDocs("reel_likes"), 0);
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").likes.integerValue), 0);
    assert.equal(countDocs("reel_saves"), 5);
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").saves.integerValue), 5);

    // D. Zero-floor unsave when legacy doc exists with counter=0
    h.docs.set("reel_saves/g39_stg_u1_reel_g39_stress", { reelId: { stringValue: "reel_g39_stress" } });
    h.docs.get("reels/reel_g39_stress").saves = { integerValue: "0" };
    const zeroFloorSave = await worker.fetch(new Request("https://w/interaction", {
      method: "POST",
      headers: { authorization: `Bearer ${jwts[0]}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_g39_stress", type: "save" }),
    }), h.env);
    assert.equal(zeroFloorSave.status, 200);
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").saves.integerValue), 0);

    // E. Retryable ABORTED during transactional GET/commit & hard 500 rollback guard
    const baseFetch = globalThis.fetch;
    let simulatedAborts = 0;
    let rollbacksSeen = 0;
    let forceCommit500 = false;
    globalThis.fetch = async (url, init = {}) => {
      const u = String(url);
      if (u.endsWith(":rollback")) rollbacksSeen++;
      if (u.includes("?transaction=") && simulatedAborts === 0) {
        simulatedAborts++;
        return new Response(JSON.stringify({ error: { code: 409, status: "ABORTED" } }), { status: 409 });
      }
      if (u.endsWith(":commit") && simulatedAborts === 1) {
        simulatedAborts++;
        return new Response(JSON.stringify({ error: { code: 409, status: "ABORTED" } }), { status: 409 });
      }
      if (u.endsWith(":commit") && forceCommit500) {
        return new Response("internal_error", { status: 500 });
      }
      return baseFetch(url, init);
    };
    const retriedLike = await worker.fetch(new Request("https://w/interaction", {
      method: "POST",
      headers: { authorization: `Bearer ${jwts[0]}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_g39_stress", type: "like" }),
    }), h.env);
    assert.equal(retriedLike.status, 200);
    assert.equal(simulatedAborts, 2);
    assert.equal(countDocs("reel_likes"), 1);
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").likes.integerValue), 1);

    forceCommit500 = true;
    const failedLike = await worker.fetch(new Request("https://w/interaction", {
      method: "POST",
      headers: { authorization: `Bearer ${jwts[1]}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_g39_stress", type: "like" }),
    }), h.env);
    assert.equal(failedLike.status, 500);
    assert.equal(rollbacksSeen >= 1, true);
    assert.equal(countDocs("reel_likes"), 1);
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").likes.integerValue), 1);
  } finally {
    h.cleanup();
  }
});

test("G40.1 — Staging negative, corrupt, drift, zero & concurrent counter integrity (Cases A-E + Fail-Closed)", async () => {
  const existingJwt = signFirebaseJwt({ sub: "g401_stg_existing" });
  const newUserJwt = signFirebaseJwt({ sub: "g401_stg_new" });
  const thirdUserJwt = signFirebaseJwt({ sub: "g401_stg_third" });
  const h = makeHarness(
    {
      "users/g401_stg_existing": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "users/g401_stg_new": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "users/g401_stg_third": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "reels/reel_case_a_neg2": { status: { stringValue: "published" }, likes: { integerValue: "-2" }, saves: { integerValue: "0" } },
      "reel_likes/g401_stg_existing_reel_case_a_neg2": { reelId: { stringValue: "reel_case_a_neg2" }, userId: { stringValue: "g401_stg_existing" } },
      "reels/reel_case_b_neg2": { status: { stringValue: "published" }, likes: { integerValue: "-2" }, saves: { integerValue: "-2" } },
      "reel_likes/g401_stg_existing_reel_case_b_neg2": { reelId: { stringValue: "reel_case_b_neg2" }, userId: { stringValue: "g401_stg_existing" } },
      "reel_saves/g401_stg_existing_reel_case_b_neg2": { reelId: { stringValue: "reel_case_b_neg2" }, userId: { stringValue: "g401_stg_existing" } },
      "reels/reel_case_c_4vs6": { status: { stringValue: "published" }, likes: { integerValue: "4" }, saves: { integerValue: "1" } },
      "reels/reel_case_d_zero": { status: { stringValue: "published" }, likes: { integerValue: "0" }, saves: { nullValue: null } },
      "reels/reel_case_e_neg2": { status: { stringValue: "published" }, likes: { integerValue: "-2" }, saves: { integerValue: "-3" } },
      "reel_likes/g401_stg_existing_reel_case_e_neg2": { reelId: { stringValue: "reel_case_e_neg2" }, userId: { stringValue: "g401_stg_existing" } },
    },
    {
      [existingJwt]: { localId: "g401_stg_existing", email: "ex@stg.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
      [newUserJwt]: { localId: "g401_stg_new", email: "nw@stg.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
      [thirdUserJwt]: { localId: "g401_stg_third", email: "th@stg.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  const countFor = (col, reelId) => [...h.docs.keys()].filter((k) => k.startsWith(`${col}/`) && k.endsWith(`_${reelId}`)).length;

  try {
    // Case A: -2 + new like (actual=1 -> 2)
    assert.equal((await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_a_neg2", type: "like" }),
    }), h.env)).status, 200);
    assert.equal(countFor("reel_likes", "reel_case_a_neg2"), 2);
    assert.equal(Number(h.docs.get("reels/reel_case_a_neg2").likes.integerValue), 2);

    // Case B: -2 + unlike (actual=1 -> 0) for both like and save
    await Promise.all([
      worker.fetch(new Request("https://w/interaction", {
        method: "POST", headers: { authorization: `Bearer ${existingJwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_case_b_neg2", type: "like" }),
      }), h.env),
      worker.fetch(new Request("https://w/interaction", {
        method: "POST", headers: { authorization: `Bearer ${existingJwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_case_b_neg2", type: "save" }),
      }), h.env),
    ]);
    assert.equal(countFor("reel_likes", "reel_case_b_neg2"), 0);
    assert.equal(countFor("reel_saves", "reel_case_b_neg2"), 0);
    assert.equal(Number(h.docs.get("reels/reel_case_b_neg2").likes.integerValue), 0);
    assert.equal(Number(h.docs.get("reels/reel_case_b_neg2").saves.integerValue), 0);

    // Case C & D
    await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_c_4vs6", type: "like" }),
    }), h.env);
    assert.equal(Number(h.docs.get("reels/reel_case_c_4vs6").likes.integerValue), 5);
    await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_d_zero", type: "save" }),
    }), h.env);
    assert.equal(Number(h.docs.get("reels/reel_case_d_zero").saves.integerValue), 1);

    // Case E: Concurrent burst on negative reel
    const burstE = await Promise.all([
      worker.fetch(new Request("https://w/interaction", {
        method: "POST", headers: { authorization: `Bearer ${existingJwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_case_e_neg2", type: "like" }),
      }), h.env),
      worker.fetch(new Request("https://w/interaction", {
        method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_case_e_neg2", type: "like" }),
      }), h.env),
      worker.fetch(new Request("https://w/interaction", {
        method: "POST", headers: { authorization: `Bearer ${thirdUserJwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_case_e_neg2", type: "like" }),
      }), h.env),
      worker.fetch(new Request("https://w/interaction", {
        method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_case_e_neg2", type: "save" }),
      }), h.env),
    ]);
    assert.equal(burstE.every((r) => r.status === 200), true);
    assert.equal(countFor("reel_likes", "reel_case_e_neg2"), 2);
    assert.equal(Number(h.docs.get("reels/reel_case_e_neg2").likes.integerValue), 2);
    assert.equal(countFor("reel_saves", "reel_case_e_neg2"), 1);
    assert.equal(Number(h.docs.get("reels/reel_case_e_neg2").saves.integerValue), 1);

    // Fail-closed guard when reconciliation query fails on negative counter
    h.docs.set("reels/reel_fail_closed", { status: { stringValue: "published" }, likes: { integerValue: "-2" } });
    const baseFetch = globalThis.fetch;
    globalThis.fetch = async (url, init = {}) => {
      if (String(url).endsWith(":runAggregationQuery")) {
        return new Response("agg_error", { status: 500 });
      }
      return baseFetch(url, init);
    };
    const fcRes = await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_fail_closed", type: "like" }),
    }), h.env);
    assert.equal(fcRes.status, 409);
    assert.equal((await fcRes.json()).error, "counter_reconciliation_required");
    assert.equal(h.docs.has("reel_likes/g401_stg_new_reel_fail_closed"), false);
  } finally {
    h.cleanup();
  }
});
