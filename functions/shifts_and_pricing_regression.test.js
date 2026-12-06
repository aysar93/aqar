const { test } = require('node:test');
const assert = require('node:assert/strict');
const policy = require('./booking_policy');

test('pricingConfig supports all 7 daily shift combinations, overnight night shift, and preserves kind', () => {
  const m = { id: 'shift_morning_1795817158244224', kind: 'morning', name: 'الفترة الصباحية', checkInMinute: 480, checkOutMinute: 840, price: 100000 };
  const e = { id: 'shift_evening_1795817158244296', kind: 'evening', name: 'الفترة المسائية', checkInMinute: 900, checkOutMinute: 1260, price: 150000 };
  const n = { id: 'shift_night_1795817158244333', kind: 'night', name: 'الفترة الليلية', checkInMinute: 1320, checkOutMinute: 480, price: 170000 };
  const f = { id: 'shift_fullday_1796332454847987', kind: 'full_day', name: 'يوم كامل', checkInMinute: 480, checkOutMinute: 1380, price: 250000 };

  const combos = [
    [m],
    [e],
    [n],
    [m, e],
    [m, e, n],
    [f],
    [m, e, n, f],
  ];

  for (const shifts of combos) {
    const cfg = policy.pricingConfig({ pricingMode: 'shifts', deposit: 50000, shifts });
    assert.equal(cfg.pricingMode, 'shifts');
    assert.equal(cfg.shifts.length, shifts.length);
    assert.deepEqual(cfg.shifts.map(s => s.kind), shifts.map(s => s.kind));
  }
});

test('quote computes overnight night shift accurately and rejects disabled/missing shifts', () => {
  const venue = {
    pricingMode: 'shifts',
    price: 100000,
    deposit: 50000,
    shifts: [
      { id: 'shift_morning_1795817158244224', kind: 'morning', name: 'الفترة الصباحية', checkInMinute: 480, checkOutMinute: 840, price: 100000 },
      { id: 'shift_evening_1795817158244296', kind: 'evening', name: 'الفترة المسائية', checkInMinute: 900, checkOutMinute: 1260, price: 150000 },
      { id: 'shift_night_1795817158244333', kind: 'night', name: 'الفترة الليلية', checkInMinute: 1320, checkOutMinute: 480, price: 170000 },
    ],
  };

  // Night shift: 2026-12-20 22:00 Baghdad (19:00 UTC) -> 2026-12-21 08:00 Baghdad (05:00 UTC) = 10 hours
  const start = Date.UTC(2026, 11, 20, 19, 0, 0);
  const end = start + 10 * 3600 * 1000;
  const q = policy.quote(venue, { shiftId: 'shift_night_1795817158244333', start, end });
  assert.equal(q.total, 170000);
  assert.equal(q.pricing.kind, 'night');

  // Disabled/unconfigured full_day shift MUST be rejected
  assert.throws(
    () => policy.quote(venue, { shiftId: 'shift_fullday_1796332454847987', start, end: start + 15 * 3600 * 1000 }),
    /اختر شفتاً/
  );

  // Explicit enabled: false shift MUST be rejected
  const venueWithDisabled = {
    ...venue,
    shifts: [...venue.shifts, { id: 'shift_disabled', kind: 'full_day', name: 'يوم كامل', checkInMinute: 480, checkOutMinute: 1380, price: 250000, enabled: false }],
  };
  assert.throws(
    () => policy.quote(venueWithDisabled, { shiftId: 'shift_disabled', start, end: start + 15 * 3600 * 1000 }),
    /اختر شفتاً/
  );
});

