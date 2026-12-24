'use strict';

/**
 * G63 — Scheduled Reminder Reliability, Crash Recovery, Partial Recipient Retry,
 * Cursor Pagination Scalability (100 / 101 / 250 / 500 due appointments),
 * and Asia/Baghdad Timezone Edge-Case Tests.
 */
const test = require('node:test');
const assert = require('node:assert/strict');
const { _rpSendAppointmentRemindersCore } = require('./residential_projects_functions');
const { baghdadDateTimeToUtcMs, isValidAppointmentDate } = require('./residential_projects_policy');

/**
 * Lightweight in-memory Firestore mock supporting cursor pagination (`startAfter`),
 * `where(..., 'in', ...)`, `limit`, and serialized `runTransaction` for deterministic
 * 500-appointment scalability & crash-recovery verification.
 */
function createMemoryFirestore(initialDocs = {}) {
  const store = new Map();
  for (const [col, docs] of Object.entries(initialDocs)) {
    const colMap = new Map();
    for (const [id, data] of Object.entries(docs)) {
      colMap.set(id, { ...data });
    }
    store.set(col, colMap);
  }
  const getCol = (name) => {
    if (!store.has(name)) store.set(name, new Map());
    return store.get(name);
  };

  function makeDocRef(colName, id) {
    return {
      id,
      _colName: colName,
      async get() {
        const m = getCol(colName);
        const exists = m.has(id);
        return { id, exists, data: () => (exists ? { ...m.get(id) } : undefined) };
      },
      async set(data, opts) {
        const m = getCol(colName);
        const prev = opts && opts.merge && m.has(id) ? m.get(id) : {};
        m.set(id, { ...prev, ...data });
      },
      async update(data) {
        const m = getCol(colName);
        if (!m.has(id)) throw new Error(`not_found:${colName}/${id}`);
        m.set(id, { ...m.get(id), ...data });
      },
    };
  }

  function makeQuery(colName, filters = [], lim = null, afterId = null) {
    return {
      where(field, op, val) {
        return makeQuery(colName, [...filters, { field, op, val }], lim, afterId);
      },
      orderBy() {
        return makeQuery(colName, filters, lim, afterId);
      },
      limit(n) {
        return makeQuery(colName, filters, n, afterId);
      },
      startAfter(cursor) {
        const key = typeof cursor === 'string' ? cursor : cursor.id;
        return makeQuery(colName, filters, lim, key);
      },
      async get() {
        const m = getCol(colName);
        let entries = Array.from(m.entries()).sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
        entries = entries.filter(([, d]) =>
          filters.every((f) => {
            if (f.op === 'in') return Array.isArray(f.val) && f.val.includes(d[f.field]);
            if (f.op === '==') return d[f.field] === f.val;
            return true;
          })
        );
        if (afterId !== null) {
          entries = entries.filter(([id]) => id > afterId);
        }
        if (lim !== null) entries = entries.slice(0, lim);
        const docs = entries.map(([id, d]) => ({ id, exists: true, data: () => ({ ...d }) }));
        return { empty: docs.length === 0, size: docs.length, docs };
      },
    };
  }

  return {
    _store: store,
    collection(colName) {
      return {
        doc: (id) => makeDocRef(colName, id || `auto_${Math.random().toString(36).slice(2)}`),
        add: async (data) => {
          const id = `auto_${Math.random().toString(36).slice(2)}`;
          getCol(colName).set(id, { ...data });
          return makeDocRef(colName, id);
        },
        where: (field, op, val) => makeQuery(colName, [{ field, op, val }]),
        limit: (n) => makeQuery(colName, [], n),
      };
    },
    async runTransaction(fn) {
      const tx = {
        get: (ref) => ref.get(),
        set: (ref, data, opts) => ref.set(data, opts),
        update: (ref, data) => ref.update(data),
      };
      return fn(tx);
    },
  };
}

test('G63 Scalability: Cursor Pagination processes 100, 101, 250, and 500 due appointments with mixed cancelled/stale records without starvation', async () => {
  const apptAtMs = baghdadDateTimeToUtcMs('2027-01-10', '10:00');
  const nowMs = apptAtMs - 60 * 60 * 1000;

  for (const targetDue of [100, 101, 250, 500]) {
    const docs = {};
    for (let i = 0; i < targetDue; i++) {
      docs[`due_${String(i).padStart(4, '0')}`] = {
        appointmentId: `due_${String(i).padStart(4, '0')}`,
        referenceCode: `APT-${i}`,
        projectId: 'p1',
        projectName: 'مشروع الأنبار',
        customerUid: `cust_${i}`,
        managerUid: 'mgr_1',
        confirmedDate: '2027-01-10',
        confirmedTime: '10:00',
        appointmentAtMs: apptAtMs,
        status: 'confirmed',
        reminderStatus: 'pending',
        reminderRevision: 1,
        reminderAttempts: 0,
      };
    }
    // Mix in cancelled + future not-yet-due + stale claim (> 5 min)
    docs.cancelled_1 = {
      status: 'cancelled_by_customer',
      reminderStatus: 'pending',
      appointmentAtMs: apptAtMs,
    };
    docs.stale_1 = {
      appointmentId: 'stale_1',
      referenceCode: 'APT-STALE',
      projectId: 'p1',
      customerUid: 'cust_stale',
      managerUid: null,
      confirmedDate: '2027-01-10',
      confirmedTime: '10:00',
      appointmentAtMs: apptAtMs,
      status: 'confirmed',
      reminderStatus: 'claimed',
      reminderClaimedAtMs: nowMs - 10 * 60 * 1000,
      reminderRevision: 1,
      reminderAttempts: 0,
    };

    const db = createMemoryFirestore({ rp_appointments: docs });
    const sentKeys = [];
    const summary = await _rpSendAppointmentRemindersCore({
      firestore: db,
      nowMs,
      batchSize: 100,
      maxBatches: 10,
      emitNotificationOverride: async (p) => {
        sentKeys.push(p.dedupeKey);
      },
    });

    assert.equal(summary.sent, targetDue + 1, `Expected ${targetDue + 1} sent (due + stale recovery)`);
    assert.ok(summary.batches >= Math.ceil((targetDue + 2) / 100));

    // Second run must send 0 (no re-processing)
    const run2 = await _rpSendAppointmentRemindersCore({
      firestore: db,
      nowMs: nowMs + 60000,
      emitNotificationOverride: async () => {
        throw new Error('should_not_send_twice');
      },
    });
    assert.equal(run2.sent, 0);
  }
});

test('G63 Reliability: Partial Recipient Failure retries ONLY failed recipient, and Max Attempts caps at failed_permanent', async () => {
  const apptAtMs = baghdadDateTimeToUtcMs('2027-01-15', '12:00');
  const nowMs = apptAtMs - 60 * 60 * 1000;

  const db = createMemoryFirestore({
    rp_appointments: {
      appt_partial: {
        appointmentId: 'appt_partial',
        referenceCode: 'APT-PARTIAL',
        projectId: 'p1',
        customerUid: 'cust_1',
        managerUid: 'mgr_1',
        confirmedDate: '2027-01-15',
        confirmedTime: '12:00',
        appointmentAtMs: apptAtMs,
        status: 'confirmed',
        reminderStatus: 'pending',
        reminderRevision: 1,
        reminderAttempts: 0,
      },
      appt_always_fail: {
        appointmentId: 'appt_always_fail',
        referenceCode: 'APT-FAIL',
        projectId: 'p1',
        customerUid: 'cust_2',
        managerUid: null,
        confirmedDate: '2027-01-15',
        confirmedTime: '12:00',
        appointmentAtMs: apptAtMs,
        status: 'confirmed',
        reminderStatus: 'pending',
        reminderRevision: 1,
        reminderAttempts: 0,
      },
    },
  });

  const deliveredTo = [];
  let failMgrOnce = true;

  // Attempt 1: cust_1 succeeds, mgr_1 fails -> appt_partial becomes failed_retryable with reminderCustomerSent=true
  await _rpSendAppointmentRemindersCore({
    firestore: db,
    nowMs,
    emitNotificationOverride: async (p) => {
      if (p.recipientUid === 'cust_2') throw new Error('perm_fail');
      if (p.recipientUid === 'mgr_1' && failMgrOnce) {
        failMgrOnce = false;
        throw new Error('mgr_temp_fail');
      }
      deliveredTo.push(p.recipientUid);
    },
  });
  const after1 = (await db.collection('rp_appointments').doc('appt_partial').get()).data();
  assert.equal(after1.reminderStatus, 'failed_retryable');
  assert.equal(after1.reminderCustomerSent, true);
  assert.equal(after1.reminderManagerSent, false);

  // Attempt 2: Retry MUST send ONLY to mgr_1 (NOT cust_1 again!)
  await _rpSendAppointmentRemindersCore({
    firestore: db,
    nowMs: nowMs + 60000,
    emitNotificationOverride: async (p) => {
      if (p.recipientUid === 'cust_2') throw new Error('perm_fail');
      deliveredTo.push(p.recipientUid);
    },
  });
  const after2 = (await db.collection('rp_appointments').doc('appt_partial').get()).data();
  assert.equal(after2.reminderStatus, 'sent');
  assert.deepEqual(deliveredTo, ['cust_1', 'mgr_1'], 'Customer must NOT be re-notified when only manager failed');

  // Attempt 3: appt_always_fail hits max 3 attempts -> failed_permanent
  await _rpSendAppointmentRemindersCore({
    firestore: db,
    nowMs: nowMs + 120000,
    emitNotificationOverride: async () => {
      throw new Error('perm_fail');
    },
  });
  const after3 = (await db.collection('rp_appointments').doc('appt_always_fail').get()).data();
  assert.equal(after3.reminderStatus, 'failed_permanent');
  assert.equal(after3.reminderAttempts, 3);
});

test('G63 Asia/Baghdad Timezone Boundaries: midnight, day-crossing, month-end, year-end, invalid leap date', () => {
  // 2026-12-31 00:00 Baghdad == 2026-12-30 21:00 UTC (crosses previous UTC day!)
  assert.equal(baghdadDateTimeToUtcMs('2026-12-31', '00:00'), Date.UTC(2026, 11, 30, 21, 0, 0, 0));
  // 2026-12-31 23:59 Baghdad == 2026-12-31 20:59 UTC
  assert.equal(baghdadDateTimeToUtcMs('2026-12-31', '23:59'), Date.UTC(2026, 11, 31, 20, 59, 0, 0));
  // 2027-01-01 01:30 Baghdad == 2026-12-31 22:30 UTC (crosses previous UTC year!)
  assert.equal(baghdadDateTimeToUtcMs('2027-01-01', '01:30'), Date.UTC(2026, 11, 31, 22, 30, 0, 0));
  // Non-leap Feb 29 rejected, leap 2028-02-29 accepted
  assert.equal(isValidAppointmentDate('2026-02-29'), false);
  assert.equal(isValidAppointmentDate('2028-02-29'), true);
});
