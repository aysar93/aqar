import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import crypto from "node:crypto";
import worker, {
  isValidVideoSignature,
  parseIsoBmffDurationSeconds,
  setJwksForTesting,
} from "../src/index.js";

const { privateKey: TEST_PRIV_KEY, publicKey: TEST_PUB_KEY } =
  crypto.generateKeyPairSync("rsa", { modulusLength: 2048 });
const TEST_JWK = {
  ...TEST_PUB_KEY.export({ format: "jwk" }),
  kid: "test-kid-prod-1",
  use: "sig",
  alg: "RS256",
};
const VALID_WEBM = new Uint8Array([
  0x1a, 0x45, 0xdf, 0xa3, 0x9f, 0x42, 0x86, 0x81, 0x01, 0x42, 0xf7, 0x81, 0x01,
]);

function u32be(v) {
  const b = new Uint8Array(4);
  new DataView(b.buffer).setUint32(0, v >>> 0, false);
  return b;
}

function makeBox(type, payload) {
  const p = payload instanceof Uint8Array ? payload : new Uint8Array(payload);
  const out = new Uint8Array(8 + p.byteLength);
  out.set(u32be(out.byteLength), 0);
  out.set([type.charCodeAt(0), type.charCodeAt(1), type.charCodeAt(2), type.charCodeAt(3)], 4);
  out.set(p, 8);
  return out;
}

function concatBytes(...arrays) {
  const total = arrays.reduce((s, a) => s + a.byteLength, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const a of arrays) {
    out.set(a, offset);
    offset += a.byteLength;
  }
  return out;
}

function buildMp4WithDuration({
  mvhdSeconds = 5,
  trackSeconds = null,
  includeMvhd = true,
  extraBytes = 1500,
} = {}) {
  const ftyp = makeBox("ftyp", new Uint8Array([0x69, 0x73, 0x6f, 0x6d, 0, 0, 0, 1]));
  const moovChildren = [];
  if (includeMvhd) {
    const mvhdPayload = new Uint8Array(100);
    new DataView(mvhdPayload.buffer).setUint32(12, 1000, false);
    new DataView(mvhdPayload.buffer).setUint32(16, Math.round(mvhdSeconds * 1000), false);
    moovChildren.push(makeBox("mvhd", mvhdPayload));
  }
  if (trackSeconds != null) {
    const mdhdPayload = new Uint8Array(24);
    new DataView(mdhdPayload.buffer).setUint32(12, 1000, false);
    new DataView(mdhdPayload.buffer).setUint32(16, Math.round(trackSeconds * 1000), false);
    moovChildren.push(makeBox("trak", makeBox("mdia", makeBox("mdhd", mdhdPayload))));
  }
  const moov = makeBox("moov", concatBytes(...moovChildren));
  const mdat = makeBox("mdat", new Uint8Array(Math.max(16, extraBytes)));
  return concatBytes(ftyp, moov, mdat);
}

const VALID_MP4 = buildMp4WithDuration({ mvhdSeconds: 5, trackSeconds: 5, extraBytes: 1500 });

function b64url(input) {
  const buf = Buffer.isBuffer(input) ? input : Buffer.from(String(input), "utf8");
  return buf.toString("base64").replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function signFirebaseJwt({
  sub = "owner_1",
  aud = "aqar-9f3f9",
  iss = "https://securetoken.google.com/aqar-9f3f9",
  expOffsetSec = 3600,
  kid = TEST_JWK.kid,
} = {}) {
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT", kid }));
  const payload = b64url(JSON.stringify({ aud, iss, sub, iat: now - 10, exp: now + expOffsetSec }));
  const msg = `${header}.${payload}`;
  const sig = crypto.sign("RSA-SHA256", Buffer.from(msg), TEST_PRIV_KEY);
  return `${msg}.${b64url(sig)}`;
}

const { privateKey: SA_PRIV_KEY } = crypto.generateKeyPairSync("rsa", { modulusLength: 2048 });
const SA_PEM = SA_PRIV_KEY.export({ type: "pkcs8", format: "pem" });

function readDotted(fields, fieldPath) {
  const parts = String(fieldPath || "").split(".");
  let cur = fields;
  for (let i = 0; i < parts.length; i++) {
    if (!cur || typeof cur !== "object") return null;
    const val = cur[parts[i]];
    if (i === parts.length - 1) return val || null;
    cur = val?.mapValue?.fields;
  }
  return null;
}

function makeHarness(initialDocs = {}, tokenAccounts = {}) {
  const origFetch = globalThis.fetch;
  setJwksForTesting(new Map([[TEST_JWK.kid, TEST_JWK]]));

  const r2 = new Map();
  const docs = new Map(
    Object.entries(initialDocs).map(([k, v]) => [k, JSON.parse(JSON.stringify(v))]),
  );
  const versions = new Map([...docs.keys()].map((k) => [k, 1]));
  const bumpVer = (k) => versions.set(k, (versions.get(k) || 0) + 1);
  const txReads = new Map();
  let nextTx = 1;

  const env = {
    ENVIRONMENT: "production",
    FIREBASE_PROJECT_ID: "aqar-9f3f9",
    FIREBASE_WEB_API_KEY: "prod-api-key",
    R2_PUBLIC_BASE_URL: "https://pub-c550d5a8e7784ce0add189f2914961ed.r2.dev",
    FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({
      project_id: "aqar-9f3f9",
      client_email: "sa@aqar-9f3f9.iam.gserviceaccount.com",
      private_key: SA_PEM,
    }),
    REELS_BUCKET: {
      async put(key, value) { r2.set(key, value); },
      async delete(key) { r2.delete(key); },
    },
  };

  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    if (u.startsWith("https://oauth2.googleapis.com/token")) {
      return new Response(JSON.stringify({ access_token: "sa-token", expires_in: 3600 }), { status: 200 });
    }
    if (u.startsWith("https://identitytoolkit.googleapis.com/v1/accounts:lookup")) {
      const body = JSON.parse(init.body || "{}");
      const acc = tokenAccounts[body.idToken];
      if (!acc) return new Response(JSON.stringify({ error: { message: "INVALID_ID_TOKEN" } }), { status: 400 });
      return new Response(JSON.stringify({ users: [acc] }), { status: 200 });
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
        if (tx && txReads.has(tx)) txReads.get(tx).set(docPath, versions.get(docPath) || 0);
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
      setJwksForTesting(null);
    },
  };
}

test("production health endpoint returns 200 and production metadata", async () => {
  const h = makeHarness();
  try {
    const res = await worker.fetch(new Request("https://aqar-reels-api.workers.dev/health"), h.env);
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), {
      ok: true,
      service: "aqar-reels-api",
      environment: "production",
      firebaseProjectId: "aqar-9f3f9",
    });
  } finally {
    h.cleanup();
  }
});

test("fail-closed guard blocks Production Worker if pointed to Staging Firebase or Staging R2", async () => {
  const h = makeHarness();
  try {
    const stgProj = { ...h.env, FIREBASE_PROJECT_ID: "aqar-bookings-test-20261009" };
    assert.equal((await worker.fetch(new Request("https://w/health"), stgProj)).status, 500);

    const stgR2 = { ...h.env, R2_PUBLIC_BASE_URL: "https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev" };
    assert.equal((await worker.fetch(new Request("https://w/health"), stgR2)).status, 500);

    const stgEnv = { ...h.env, ENVIRONMENT: "staging" };
    assert.equal((await worker.fetch(new Request("https://w/health"), stgEnv)).status, 500);
  } finally {
    h.cleanup();
  }
});

test("isValidVideoSignature accepts MP4/MOV/M4V and rejects WebM & spoofed HTML", () => {
  assert.equal(isValidVideoSignature(VALID_MP4, "video/mp4"), true);
  assert.equal(isValidVideoSignature(VALID_MP4, "video/quicktime"), true);
  assert.equal(isValidVideoSignature(VALID_MP4, "video/x-m4v"), true);
  assert.equal(isValidVideoSignature(VALID_WEBM, "video/webm"), false);
  assert.equal(
    isValidVideoSignature(new TextEncoder().encode("<html><html><html>"), "video/mp4"),
    false,
  );
});

test("RS256 JWT verification rejects staging-issued tokens, tampered JWTs, anonymous & blocked users", async () => {
  const stagingJwt = signFirebaseJwt({
    sub: "owner_1",
    aud: "aqar-bookings-test-20261009",
    iss: "https://securetoken.google.com/aqar-bookings-test-20261009",
  });
  const ownerJwt = signFirebaseJwt({ sub: "owner_1" });
  const tamperedJwt = `${ownerJwt.slice(0, -4)}AAAA`;
  const blockedJwt = signFirebaseJwt({ sub: "blocked_1" });
  const anonJwt = signFirebaseJwt({ sub: "anon_1" });

  const h = makeHarness(
    {
      "users/owner_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "users/blocked_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: true } },
      "properties/prop_1": { userId: { stringValue: "owner_1" } },
      "settings/reels": { uploadsEnabled: { booleanValue: true }, minSizeKb: { integerValue: "1" } },
    },
    {
      [stagingJwt]: { localId: "owner_1", email: "o@p.test", providerUserInfo: [{ providerId: "password" }] },
      [blockedJwt]: { localId: "blocked_1", email: "b@p.test", providerUserInfo: [{ providerId: "password" }] },
      [anonJwt]: { localId: "anon_1", providerUserInfo: [] },
    },
  );
  try {
    const rStg = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=v.mp4", {
      method: "POST", headers: { authorization: `Bearer ${stagingJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(rStg.status, 401);

    const rTamp = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=v.mp4", {
      method: "POST", headers: { authorization: `Bearer ${tamperedJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(rTamp.status, 401);

    const rAnon = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=v.mp4", {
      method: "POST", headers: { authorization: `Bearer ${anonJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(rAnon.status, 403);
    assert.equal((await rAnon.json()).error, "registered_account_required");

    const rBlk = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=v.mp4", {
      method: "POST", headers: { authorization: `Bearer ${blockedJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(rBlk.status, 403);
    assert.equal((await rBlk.json()).error, "account_blocked");
  } finally {
    h.cleanup();
  }
});

test("G20 server duration validation, WEBM exclusion, spoofed mvhd detection, and dynamic settings", async () => {
  const adminJwt = signFirebaseJwt({ sub: "admin_1" });
  const ownerJwt = signFirebaseJwt({ sub: "owner_1" });
  const h = makeHarness(
    {
      "users/admin_1": { isAdmin: { booleanValue: true }, isBlocked: { booleanValue: false } },
      "users/owner_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "properties/prop_1": { userId: { stringValue: "owner_1" } },
      "settings/reels": {
        uploadsEnabled: { booleanValue: true },
        maxDurationSeconds: { integerValue: "30" },
        minSizeKb: { integerValue: "1" },
      },
    },
    {
      [adminJwt]: { localId: "admin_1", email: "a@p.test", providerUserInfo: [{ providerId: "password" }] },
      [ownerJwt]: { localId: "owner_1", email: "o@p.test", providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    // WEBM excluded -> 400 unsupported_video_type
    const rWebm = await worker.fetch(new Request("https://w/upload?fileName=clip.webm", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/webm" }, body: VALID_WEBM,
    }), h.env);
    assert.equal(rWebm.status, 400);
    assert.equal((await rWebm.json()).error, "unsupported_video_type");

    // 15s MP4 -> 201
    const ok15 = await worker.fetch(new Request("https://w/upload?fileName=ok15.mp4", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" },
      body: buildMp4WithDuration({ mvhdSeconds: 15, trackSeconds: 15, extraBytes: 1500 }),
    }), h.env);
    assert.equal(ok15.status, 201);
    assert.equal((await ok15.json()).durationSeconds, 15);

    // 31s -> 400 video_duration_exceeded + owner quota slot released
    const over31 = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=over.m4v", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/x-m4v" },
      body: buildMp4WithDuration({ mvhdSeconds: 31, extraBytes: 1500 }),
    }), h.env);
    assert.equal(over31.status, 400);
    assert.equal((await over31.json()).error, "video_duration_exceeded");
    const day = new Date().toISOString().slice(0, 10);
    assert.equal(h.docs.get(`property_video_upload_limits/owner_1_${day}`).count.integerValue, "0");

    // Spoofed mvhd -> 400 video_duration_exceeded
    const spoofed = await worker.fetch(new Request("https://w/upload?fileName=spoof.mp4", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" },
      body: buildMp4WithDuration({ mvhdSeconds: 4, trackSeconds: 45, extraBytes: 1500 }),
    }), h.env);
    assert.equal(spoofed.status, 400);
    assert.equal((await spoofed.json()).error, "video_duration_exceeded");

    // Missing mvhd -> 400 unreadable_video_duration
    const noMvhd = await worker.fetch(new Request("https://w/upload?fileName=nomvhd.mp4", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" },
      body: buildMp4WithDuration({ includeMvhd: false, extraBytes: 1500 }),
    }), h.env);
    assert.equal(noMvhd.status, 400);
    assert.equal((await noMvhd.json()).error, "unreadable_video_duration");

    // Real sample duration check
    const samplePath = "C:\\Users\\AL-NOOR\\.gemini\\antigravity\\brain\\110efef9-b0d8-4732-b69f-01014ab4fb7f\\scratch\\g18_prop_v1.mp4";
    if (fs.existsSync(samplePath)) {
      const parsed = parseIsoBmffDurationSeconds(new Uint8Array(fs.readFileSync(samplePath)));
      assert.ok(parsed && parsed.effectiveSeconds > 3.5 && parsed.effectiveSeconds < 4.5);
    }
  } finally {
    h.cleanup();
  }
});

test("G20 atomic quota blocks concurrent burst [201, 429, 429]", async () => {
  const ownerJwt = signFirebaseJwt({ sub: "owner_1" });
  const h = makeHarness(
    {
      "users/owner_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "properties/prop_1": { userId: { stringValue: "owner_1" } },
      "settings/reels": { uploadsEnabled: { booleanValue: true }, minSizeKb: { integerValue: "1" } },
    },
    {
      [ownerJwt]: { localId: "owner_1", email: "o@p.test", providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    const resList = await Promise.all([1, 2, 3].map(() =>
      worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=race.mp4", {
        method: "POST",
        headers: {
          authorization: `Bearer ${ownerJwt}`,
          "content-type": "video/mp4",
          "content-length": String(VALID_MP4.byteLength),
        },
        body: VALID_MP4,
      }), h.env)
    ));
    assert.deepEqual(resList.map((r) => r.status).sort(), [201, 429, 429]);
    assert.equal(h.r2.size, 1);
  } finally {
    h.cleanup();
  }
});

test("G20 pending session lifecycle, delete-property-video, deleteReel, CORS & P0-02 routes", async () => {
  const adminJwt = signFirebaseJwt({ sub: "admin_1" });
  const ownerJwt = signFirebaseJwt({ sub: "owner_1" });
  const otherJwt = signFirebaseJwt({ sub: "other_2" });
  const blockedJwt = signFirebaseJwt({ sub: "blocked_1" });
  const h = makeHarness(
    {
      "users/admin_1": { isAdmin: { booleanValue: true }, isBlocked: { booleanValue: false } },
      "users/owner_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "users/other_2": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "users/blocked_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: true } },
      "properties/prop_1": { userId: { stringValue: "owner_1" }, videoUrl: { stringValue: "" } },
      "properties/prop_2": { userId: { stringValue: "owner_1" }, videoUrl: { stringValue: "" } },
      "reels/reel_existing_001": { status: { stringValue: "published" }, views: { integerValue: "5" }, likes: { integerValue: "2" }, saves: { integerValue: "0" }, reports: { integerValue: "0" } },
      "settings/reels": { uploadsEnabled: { booleanValue: true }, minSizeKb: { integerValue: "1" } },
    },
    {
      [adminJwt]: { localId: "admin_1", email: "a@p.test", providerUserInfo: [{ providerId: "password" }] },
      [ownerJwt]: { localId: "owner_1", email: "o@p.test", providerUserInfo: [{ providerId: "password" }] },
      [otherJwt]: { localId: "other_2", email: "o2@p.test", providerUserInfo: [{ providerId: "password" }] },
      [blockedJwt]: { localId: "blocked_1", email: "b@p.test", providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    // 1. Upload + confirmUpload + cleanup-orphans
    const up = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=p.mp4", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(up.status, 201);
    const { uploadId, publicUrl, key } = await up.json();
    assert.ok(publicUrl.startsWith("https://pub-c550d5a8e7784ce0add189f2914961ed.r2.dev/"));
    assert.ok(h.docs.has(`pending_video_uploads/${uploadId}`));

    h.docs.get("properties/prop_1").videoUrl = { stringValue: publicUrl };
    const conf = await worker.fetch(new Request("https://w/confirm-upload", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ uploadId }),
    }), h.env);
    assert.equal(conf.status, 200);
    assert.equal((await conf.json()).confirmed, true);
    assert.equal(h.docs.has(`pending_video_uploads/${uploadId}`), false);

    // 2. Non-admin cannot invoke cleanup-orphans
    const denyClean = await worker.fetch(new Request("https://w/cleanup-orphans", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" }, body: "{}",
    }), h.env);
    assert.equal(denyClean.status, 403);

    // 3. Expired orphan removed while active/linked preserved
    const orphanKey = "properties/prop_1/owner_1/old-orphan.mp4";
    h.r2.set(orphanKey, VALID_MP4);
    h.docs.set("pending_video_uploads/orphan_1", {
      uploadId: { stringValue: "orphan_1" },
      key: { stringValue: orphanKey },
      publicUrl: { stringValue: `${h.env.R2_PUBLIC_BASE_URL}/${orphanKey}` },
      expiresAtMs: { integerValue: String(Date.now() - 1000) },
    });
    const adminClean = await worker.fetch(new Request("https://w/cleanup-orphans", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "application/json" }, body: "{}",
    }), h.env);
    assert.equal(adminClean.status, 200);
    assert.equal((await adminClean.json()).deleted, 1);
    assert.equal(h.r2.has(orphanKey), false);
    assert.equal(h.r2.has(key), true);

    // 4. Shared property reference blocks delete-property-video until cleared
    h.docs.get("properties/prop_2").videoUrl = { stringValue: publicUrl };
    h.docs.get("properties/prop_1").videoUrl = { stringValue: "" };
    const retained = await worker.fetch(new Request("https://w/delete-property-video", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ propertyId: "prop_1", videoUrl: publicUrl }),
    }), h.env);
    assert.equal((await retained.json()).retained, true);
    assert.equal(h.r2.has(key), true);

    h.docs.get("properties/prop_2").videoUrl = { stringValue: "" };
    const deleted = await worker.fetch(new Request("https://w/delete-property-video", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ propertyId: "prop_1", videoUrl: publicUrl }),
    }), h.env);
    assert.equal((await deleted.json()).deletedObjects, 1);
    assert.equal(h.r2.has(key), false);

    // 5. Production CORS allows GitHub Pages and blocks localhost + evil origin
    const corsOk = await worker.fetch(new Request("https://w/health", {
      method: "OPTIONS", headers: { origin: "https://aysar93.github.io" },
    }), h.env);
    assert.equal(corsOk.status, 204);
    assert.equal(corsOk.headers.get("access-control-allow-origin"), "https://aysar93.github.io");

    const corsLocalhost = await worker.fetch(new Request("https://w/health", {
      method: "OPTIONS", headers: { origin: "http://localhost:3000" },
    }), h.env);
    assert.equal(corsLocalhost.status, 403);

    // 6. P0-02 /event missing reel 404 & blocked /interaction 403
    const evMiss = await worker.fetch(new Request("https://w/event", {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_nonexistent_999", event: "view" }),
    }), h.env);
    assert.equal(evMiss.status, 404);

    const likeBlocked = await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${blockedJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_existing_001", type: "like" }),
    }), h.env);
    assert.equal(likeBlocked.status, 403);

    // 7. G21 parity: officeClick allowed, report creates "open", deletePropertyVideo ignores synced reels/property_<id>, deleteReel cleans up interactions
    const officeClick = await worker.fetch(new Request("https://w/event", {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_existing_001", event: "officeClick" }),
    }), h.env);
    assert.equal(officeClick.status, 200);

    const reportRes = await worker.fetch(new Request("https://w/report", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_existing_001", reason: "محتوى غير مناسب", details: "اختبار" }),
    }), h.env);
    assert.equal(reportRes.status, 201);
    assert.equal(h.docs.get("reel_reports/owner_1_reel_existing_001").status.stringValue, "open");

    const syncedKey = "properties/prop_sync_1/owner_1/sync-clip.mp4";
    const syncedUrl = `${h.env.R2_PUBLIC_BASE_URL}/${syncedKey}`;
    h.r2.set(syncedKey, VALID_MP4);
    h.docs.set("properties/prop_sync_1", { userId: { stringValue: "owner_1" }, videoUrl: { stringValue: "" } });
    h.docs.set("reels/property_prop_sync_1", { videoUrl: { stringValue: syncedUrl }, status: { stringValue: "archived" } });
    const delSynced = await worker.fetch(new Request("https://w/delete-property-video", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ propertyId: "prop_sync_1", videoUrl: syncedUrl }),
    }), h.env);
    assert.equal((await delSynced.json()).deletedObjects, 1);
    assert.equal(h.r2.has(syncedKey), false);

    h.docs.set("reel_likes/owner_1_reel_existing_001", { reelId: { stringValue: "reel_existing_001" }, userId: { stringValue: "owner_1" } });
    const delReelRes = await worker.fetch(new Request("https://w/delete", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_existing_001" }),
    }), h.env);
    assert.equal(delReelRes.status, 200);
    assert.equal(h.docs.has("reel_reports/owner_1_reel_existing_001"), false);
    assert.equal(h.docs.has("reel_likes/owner_1_reel_existing_001"), false);

    // 8. G23-C quota rollback on delete-unlinked-video is atomic & idempotent
    const dayKey = new Date().toISOString().slice(0, 10);
    const quotaKey = `property_video_upload_limits/owner_1_${dayKey}`;
    if (h.docs.has(quotaKey)) {
      h.docs.get(quotaKey).lastUploadMs = { integerValue: String(Date.now() - 60000) };
    }
    const qBefore = Number(h.docs.get(quotaKey)?.count?.integerValue || 0);
    const upFail = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=pfail.mp4", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(upFail.status, 201);
    const ufData = await upFail.json();
    assert.equal(Number(h.docs.get(quotaKey).count.integerValue), qBefore + 1);

    const rb1 = await worker.fetch(new Request("https://w/delete-unlinked-video", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ propertyId: "prop_1", videoUrl: ufData.publicUrl, uploadId: ufData.uploadId }),
    }), h.env);
    assert.equal(rb1.status, 200);
    assert.equal((await rb1.json()).quotaRefunded, true);
    assert.equal(Number(h.docs.get(quotaKey).count.integerValue), qBefore);

    const rb2 = await worker.fetch(new Request("https://w/delete-unlinked-video", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ propertyId: "prop_1", videoUrl: ufData.publicUrl, uploadId: ufData.uploadId }),
    }), h.env);
    assert.equal(rb2.status, 200);
    assert.equal((await rb2.json()).quotaRefunded, false);
    assert.equal(Number(h.docs.get(quotaKey).count.integerValue), qBefore);
  } finally {
    h.cleanup();
  }
});

test("G24 — Fail-closed Property Scope security & atomic concurrent /event deduplication", async () => {
  const adminJwt = signFirebaseJwt({ sub: "admin_1" });
  const ownerJwt = signFirebaseJwt({ sub: "owner_1" });
  const anonJwt = signFirebaseJwt({ sub: "anon_1", firebase: { sign_in_provider: "anonymous" } });
  const h = makeHarness(
    {
      "users/admin_1": { isAdmin: { booleanValue: true }, isBlocked: { booleanValue: false } },
      "users/owner_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "properties/prop_1": { userId: { stringValue: "owner_1" } },
      "properties/prop_other": { userId: { stringValue: "other_user" } },
      "reels/reel_ev_001": { views: { integerValue: "0" }, propertyClicks: { integerValue: "0" } },
      "settings/reels": {
        uploadsEnabled: { booleanValue: true },
        minSizeKb: { integerValue: "1" },
        propertyMaxSizeMb: { integerValue: "10" },
        adminMaxSizeMb: { integerValue: "100" },
        maxDurationSeconds: { integerValue: "30" },
      },
    },
    {
      [adminJwt]: { localId: "admin_1", email: "a@prod.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
      [ownerJwt]: { localId: "owner_1", email: "o@prod.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
      [anonJwt]: { localId: "anon_1", disabled: false, providerUserInfo: [] },
    },
  );
  try {
    // 1. Anonymous sign_in_provider rejected with 403
    const rAnon = await worker.fetch(new Request("https://w/upload?scope=property&propertyId=prop_1&fileName=v.mp4", {
      method: "POST", headers: { authorization: `Bearer ${anonJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(rAnon.status, 403);

    // 2. scope=reel + propertyId -> 400 property_scope_mismatch
    const rMix = await worker.fetch(new Request("https://w/upload?scope=reel&propertyId=prop_1&fileName=v.mp4", {
      method: "POST", headers: { authorization: `Bearer ${adminJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(rMix.status, 400);

    // 3. Invalid scope string with propertyId -> 400 invalid_upload_scope
    const rBadScope = await worker.fetch(new Request("https://w/upload?scope=custom&propertyId=prop_1&fileName=v.mp4", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(rBadScope.status, 400);

    // 4. Empty or invalid propertyId -> 400 property_required
    for (const q of ["scope=property", "scope=property&propertyId=", "propertyId=bad/id"]) {
      const rBadId = await worker.fetch(new Request(`https://w/upload?${q}&fileName=v.mp4`, {
        method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
      }), h.env);
      assert.equal(rBadId.status, 400, `Expected 400 for query ${q}`);
    }

    // 5. Omitting scope while passing propertyId enforces property ownership & propertyMaxSizeMb (10 MB)!
    const rNoScopeUnowned = await worker.fetch(new Request("https://w/upload?propertyId=prop_other&fileName=v.mp4", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(rNoScopeUnowned.status, 403);

    const rNoScopeOversizedAdmin = await worker.fetch(new Request("https://w/upload?propertyId=prop_1&fileName=v.mp4", {
      method: "POST",
      headers: {
        authorization: `Bearer ${adminJwt}`,
        "content-type": "video/mp4",
        "content-length": String(15 * 1024 * 1024),
      },
      body: VALID_MP4,
    }), h.env);
    assert.equal(rNoScopeOversizedAdmin.status, 413);

    const rNoScopeValid = await worker.fetch(new Request("https://w/upload?propertyId=prop_1&fileName=v.mp4", {
      method: "POST", headers: { authorization: `Bearer ${ownerJwt}`, "content-type": "video/mp4" }, body: VALID_MP4,
    }), h.env);
    assert.equal(rNoScopeValid.status, 201);
    assert.equal((await rNoScopeValid.json()).scope, "property");

    // 6. Concurrent /event retries deduplicate atomically in 1 transaction
    const evBurst = await Promise.all(
      Array.from({ length: 4 }, () =>
        worker.fetch(new Request("https://w/event", {
          method: "POST",
          headers: { "content-type": "application/json", "cf-connecting-ip": "1.2.3.4" },
          body: JSON.stringify({ reelId: "reel_ev_001", event: "view" }),
        }), h.env).then((r) => r.json()),
      ),
    );
    const dupCount = evBurst.filter((x) => x.duplicate === true).length;
    assert.equal(dupCount, 3);
    assert.equal(Number(h.docs.get("reels/reel_ev_001").views.integerValue), 1);
  } finally {
    h.cleanup();
  }
});

test("G38 — /interaction executes atomically via Firestore transaction under concurrent toggles & prevents negative counters", async () => {
  const user1Jwt = signFirebaseJwt({ sub: "user_int_1" });
  const user2Jwt = signFirebaseJwt({ sub: "user_int_2" });
  const h = makeHarness(
    {
      "users/user_int_1": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "users/user_int_2": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "reels/reel_int_001": { status: { stringValue: "published" }, likes: { integerValue: "0" }, saves: { integerValue: "0" } },
    },
    {
      [user1Jwt]: { localId: "user_int_1", email: "u1@prod.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
      [user2Jwt]: { localId: "user_int_2", email: "u2@prod.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  try {
    // 1. Concurrent double-tap from user1 -> atomic tx aborts & retries cleanly: net likes == 0 (or matches doc presence)
    const doubleTap = await Promise.all([
      worker.fetch(new Request("https://w/interaction", {
        method: "POST",
        headers: { authorization: `Bearer ${user1Jwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_int_001", type: "like" }),
      }), h.env).then((r) => r.json()),
      worker.fetch(new Request("https://w/interaction", {
        method: "POST",
        headers: { authorization: `Bearer ${user1Jwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_int_001", type: "like" }),
      }), h.env).then((r) => r.json()),
    ]);
    assert.deepEqual(doubleTap.map((x) => x.active).sort(), [false, true]);
    assert.equal(h.docs.has("reel_likes/user_int_1_reel_int_001"), false);
    assert.equal(Number(h.docs.get("reels/reel_int_001").likes.integerValue), 0);

    // 2. Concurrent likes from user1 & user2 -> exactly +2 and never negative on zero-floor unlike
    await Promise.all([
      worker.fetch(new Request("https://w/interaction", {
        method: "POST",
        headers: { authorization: `Bearer ${user1Jwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_int_001", type: "like" }),
      }), h.env),
      worker.fetch(new Request("https://w/interaction", {
        method: "POST",
        headers: { authorization: `Bearer ${user2Jwt}`, "content-type": "application/json" },
        body: JSON.stringify({ reelId: "reel_int_001", type: "like" }),
      }), h.env),
    ]);
    assert.equal(Number(h.docs.get("reels/reel_int_001").likes.integerValue), 2);
    assert.equal(h.docs.has("reel_likes/user_int_1_reel_int_001"), true);
    assert.equal(h.docs.has("reel_likes/user_int_2_reel_int_001"), true);

    // 3. Even if legacy counter started at 0 while doc existed, unlike floors safely at 0
    h.docs.set("reel_saves/user_int_1_reel_int_001", { reelId: { stringValue: "reel_int_001" }, userId: { stringValue: "user_int_1" } });
    const zeroUnlike = await worker.fetch(new Request("https://w/interaction", {
      method: "POST",
      headers: { authorization: `Bearer ${user1Jwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_int_001", type: "save" }),
    }), h.env);
    assert.equal(zeroUnlike.status, 200);
    assert.equal((await zeroUnlike.json()).active, false);
    assert.equal(Number(h.docs.get("reels/reel_int_001").saves.integerValue), 0);
  } finally {
    h.cleanup();
  }
});

test("G39 — Production /interaction concurrency suite: 6-user parallel like/save, unlike/unsave, retry dedup & rollback", async () => {
  const users = Array.from({ length: 6 }, (_, i) => `g39_u${i + 1}`);
  const jwts = users.map((uid) => signFirebaseJwt({ sub: uid }));
  const docsSeed = {
    "reels/reel_g39_stress": { status: { stringValue: "published" }, likes: { integerValue: "0" }, saves: { integerValue: "0" } },
  };
  const authSeed = {};
  users.forEach((uid, i) => {
    docsSeed[`users/${uid}`] = { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } };
    authSeed[jwts[i]] = { localId: uid, email: `${uid}@prod.test`, disabled: false, providerUserInfo: [{ providerId: "password" }] };
  });

  const h = makeHarness(docsSeed, authSeed);
  const countDocs = (col) => [...h.docs.keys()].filter((k) => k.startsWith(`${col}/`) && k.endsWith("_reel_g39_stress")).length;

  try {
    // A. 6 concurrent likes from 6 distinct users -> tx contention retries cleanly, actual docs == counter == 6
    const likeResponses = await Promise.all(
      jwts.map((jwt) =>
        worker.fetch(new Request("https://w/interaction", {
          method: "POST",
          headers: { authorization: `Bearer ${jwt}`, "content-type": "application/json" },
          body: JSON.stringify({ reelId: "reel_g39_stress", type: "like" }),
        }), h.env),
      ),
    );
    assert.equal(likeResponses.every((r) => r.status === 200), true);
    assert.equal(countDocs("reel_likes"), 6);
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").likes.integerValue), 6);

    // B. 6 concurrent saves from 6 distinct users -> actual docs == counter == 6
    const saveResponses = await Promise.all(
      jwts.map((jwt) =>
        worker.fetch(new Request("https://w/interaction", {
          method: "POST",
          headers: { authorization: `Bearer ${jwt}`, "content-type": "application/json" },
          body: JSON.stringify({ reelId: "reel_g39_stress", type: "save" }),
        }), h.env),
      ),
    );
    assert.equal(saveResponses.every((r) => r.status === 200), true);
    assert.equal(countDocs("reel_saves"), 6);
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").saves.integerValue), 6);

    // C. Concurrent unlikes from all 6 users + concurrent same-user triple-save burst
    const [unlikeRes, tripleSaveRes] = await Promise.all([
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
          }), h.env).then(async (r) => ({ status: r.status, body: await r.json() })),
        ),
      ),
    ]);
    assert.equal(unlikeRes.every((r) => r.status === 200), true);
    assert.equal(tripleSaveRes.every((r) => r.status === 200), true);
    assert.equal(countDocs("reel_likes"), Number(h.docs.get("reels/reel_g39_stress").likes.integerValue));
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").likes.integerValue), 0);
    assert.equal(countDocs("reel_saves"), Number(h.docs.get("reels/reel_g39_stress").saves.integerValue));
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").saves.integerValue), 5); // 6 saves toggled 3x for user0 => false

    // D. Retryable transactional abort during commit & GET never double-increments; hard commit 500 rolls back cleanly
    const baseFetch = globalThis.fetch;
    let simulatedAborts = 0;
    let rollbacksSeen = 0;
    let forceCommit500 = false;
    globalThis.fetch = async (url, init = {}) => {
      const u = String(url);
      if (u.endsWith(":rollback")) rollbacksSeen++;
      if (u.endsWith(":commit") && simulatedAborts < 2) {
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
    const failedSave = await worker.fetch(new Request("https://w/interaction", {
      method: "POST",
      headers: { authorization: `Bearer ${jwts[1]}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_g39_stress", type: "like" }),
    }), h.env);
    assert.equal(failedSave.status, 500);
    assert.equal(rollbacksSeen >= 1, true);
    assert.equal(countDocs("reel_likes"), 1);
    assert.equal(Number(h.docs.get("reels/reel_g39_stress").likes.integerValue), 1);
  } finally {
    h.cleanup();
  }
});

test("G40.1 — Negative, corrupt, drift, zero & concurrent counter integrity (Cases A-E + Fail-Closed)", async () => {
  const existingJwt = signFirebaseJwt({ sub: "g401_existing" });
  const newUserJwt = signFirebaseJwt({ sub: "g401_new" });
  const thirdUserJwt = signFirebaseJwt({ sub: "g401_third" });
  const h = makeHarness(
    {
      "users/g401_existing": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "users/g401_new": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      "users/g401_third": { isAdmin: { booleanValue: false }, isBlocked: { booleanValue: false } },
      // Case A: likes=-2, actual=1 (newUser likes -> must become 2)
      "reels/reel_case_a_neg2": { status: { stringValue: "published" }, likes: { integerValue: "-2" }, saves: { integerValue: "0" } },
      "reel_likes/g401_existing_reel_case_a_neg2": { reelId: { stringValue: "reel_case_a_neg2" }, userId: { stringValue: "g401_existing" } },
      // Case B: likes=-2, actual=1 (existing unlike -> must become 0), plus saves=-2 actual=1
      "reels/reel_case_b_neg2": { status: { stringValue: "published" }, likes: { integerValue: "-2" }, saves: { integerValue: "-2" } },
      "reel_likes/g401_existing_reel_case_b_neg2": { reelId: { stringValue: "reel_case_b_neg2" }, userId: { stringValue: "g401_existing" } },
      "reel_saves/g401_existing_reel_case_b_neg2": { reelId: { stringValue: "reel_case_b_neg2" }, userId: { stringValue: "g401_existing" } },
      // Case C: Positive historical drift (4 vs 6 and 1 vs 2)
      "reels/reel_case_c_4vs6": { status: { stringValue: "published" }, likes: { integerValue: "4" }, saves: { integerValue: "1" } },
      ...Object.fromEntries(Array.from({ length: 6 }, (_, i) => [
        `reel_likes/seed${i}_reel_case_c_4vs6`, { reelId: { stringValue: "reel_case_c_4vs6" }, userId: { stringValue: `seed${i}` } },
      ])),
      "reel_saves/seed0_reel_case_c_4vs6": { reelId: { stringValue: "reel_case_c_4vs6" }, userId: { stringValue: "seed0" } },
      "reel_saves/g401_existing_reel_case_c_4vs6": { reelId: { stringValue: "reel_case_c_4vs6" }, userId: { stringValue: "g401_existing" } },
      // Case D & corrupt types: zero, null, string, doubleValue fraction
      "reels/reel_case_d_zero": { status: { stringValue: "published" }, likes: { integerValue: "0" }, saves: { nullValue: null } },
      "reels/reel_corrupt_types": { status: { stringValue: "published" }, likes: { stringValue: "bad" }, saves: { doubleValue: 2.5 } },
      "reel_saves/g401_existing_reel_corrupt_types": { reelId: { stringValue: "reel_corrupt_types" }, userId: { stringValue: "g401_existing" } },
      // Case E: concurrent burst on -2 reel
      "reels/reel_case_e_neg2": { status: { stringValue: "published" }, likes: { integerValue: "-2" }, saves: { integerValue: "-3" } },
      "reel_likes/g401_existing_reel_case_e_neg2": { reelId: { stringValue: "reel_case_e_neg2" }, userId: { stringValue: "g401_existing" } },
    },
    {
      [existingJwt]: { localId: "g401_existing", email: "ex@prod.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
      [newUserJwt]: { localId: "g401_new", email: "nw@prod.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
      [thirdUserJwt]: { localId: "g401_third", email: "th@prod.test", disabled: false, providerUserInfo: [{ providerId: "password" }] },
    },
  );
  const countFor = (col, reelId) => [...h.docs.keys()].filter((k) => k.startsWith(`${col}/`) && k.endsWith(`_${reelId}`)).length;

  try {
    // Case A: Like when stored=-2 & actual=1 -> repaired to 2 and matches actual docs (2) & preserves other fields!
    const resA = await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_a_neg2", type: "like" }),
    }), h.env);
    assert.equal(resA.status, 200);
    assert.equal((await resA.json()).active, true);
    assert.equal(countFor("reel_likes", "reel_case_a_neg2"), 2);
    assert.equal(Number(h.docs.get("reels/reel_case_a_neg2").likes.integerValue), 2);
    assert.equal(h.docs.get("reels/reel_case_a_neg2").status.stringValue, "published");

    // Case B: Unlike when likes=-2 & saves=-2 with actual=1 -> doc removed once, counters repaired to 0 (non-negative!)
    const resBLike = await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${existingJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_b_neg2", type: "like" }),
    }), h.env);
    const resBSave = await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${existingJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_b_neg2", type: "save" }),
    }), h.env);
    assert.equal(resBLike.status, 200);
    assert.equal(resBSave.status, 200);
    assert.equal((await resBLike.json()).active, false);
    assert.equal((await resBSave.json()).active, false);
    assert.equal(countFor("reel_likes", "reel_case_b_neg2"), 0);
    assert.equal(countFor("reel_saves", "reel_case_b_neg2"), 0);
    assert.equal(Number(h.docs.get("reels/reel_case_b_neg2").likes.integerValue), 0);
    assert.equal(Number(h.docs.get("reels/reel_case_b_neg2").saves.integerValue), 0);

    // Case C: Historical positive drift (likes=4 vs 6, saves=1 vs 2) preserves offset without worsening or negative
    await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_c_4vs6", type: "like" }),
    }), h.env);
    assert.equal(Number(h.docs.get("reels/reel_case_c_4vs6").likes.integerValue), 5); // 7 docs, still -2 offset
    await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_c_4vs6", type: "like" }),
    }), h.env);
    assert.equal(Number(h.docs.get("reels/reel_case_c_4vs6").likes.integerValue), 4);
    await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${existingJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_c_4vs6", type: "save" }),
    }), h.env);
    assert.equal(Number(h.docs.get("reels/reel_case_c_4vs6").saves.integerValue), 0);

    // Case D + corrupt string/null/doubleValue: zero -> 1 -> 0, null saves -> 1, bad string likes -> 1, double 2.5 saves unsave -> 0
    await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_d_zero", type: "like" }),
    }), h.env);
    assert.equal(Number(h.docs.get("reels/reel_case_d_zero").likes.integerValue), 1);
    await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_d_zero", type: "like" }),
    }), h.env);
    assert.equal(Number(h.docs.get("reels/reel_case_d_zero").likes.integerValue), 0);
    await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_case_d_zero", type: "save" }),
    }), h.env);
    assert.equal(Number(h.docs.get("reels/reel_case_d_zero").saves.integerValue), 1);
    await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_corrupt_types", type: "like" }),
    }), h.env);
    assert.equal(Number(h.docs.get("reels/reel_corrupt_types").likes.integerValue), 1);
    await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${existingJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_corrupt_types", type: "save" }),
    }), h.env);
    assert.equal(Number(h.docs.get("reels/reel_corrupt_types").saves.integerValue), 0);

    // Case E: Concurrent Like + Unlike + Save on -2/-3 reel simultaneously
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
    assert.equal(countFor("reel_likes", "reel_case_e_neg2"), 2); // existing removed, new & third added
    assert.equal(Number(h.docs.get("reels/reel_case_e_neg2").likes.integerValue), 2);
    assert.equal(countFor("reel_saves", "reel_case_e_neg2"), 1);
    assert.equal(Number(h.docs.get("reels/reel_case_e_neg2").saves.integerValue), 1);

    // Fail-closed guard when reconciliation query itself fails on negative counter
    h.docs.set("reels/reel_fail_closed", { status: { stringValue: "published" }, likes: { integerValue: "-2" } });
    const baseFetch = globalThis.fetch;
    globalThis.fetch = async (url, init = {}) => {
      if (String(url).endsWith(":runAggregationQuery")) {
        return new Response("agg_error", { status: 500 });
      }
      return baseFetch(url, init);
    };
    const failClosedRes = await worker.fetch(new Request("https://w/interaction", {
      method: "POST", headers: { authorization: `Bearer ${newUserJwt}`, "content-type": "application/json" },
      body: JSON.stringify({ reelId: "reel_fail_closed", type: "like" }),
    }), h.env);
    assert.equal(failClosedRes.status, 409);
    assert.equal((await failClosedRes.json()).error, "counter_reconciliation_required");
    assert.equal(h.docs.has("reel_likes/g401_new_reel_fail_closed"), false);
    assert.equal(h.docs.get("reels/reel_fail_closed").likes.integerValue, "-2");
  } finally {
    h.cleanup();
  }
});
