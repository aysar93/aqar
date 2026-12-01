const test = require('node:test');
const assert = require('node:assert/strict');
const { metadata } = require('./booking_discovery');

test('booking_discovery.metadata persists bathrooms, pools, parkingSpots, and area', () => {
  const saved = metadata({
    capacity: 20,
    bedrooms: 3,
    bathrooms: 4,
    pools: 2,
    parkingSpots: 5,
    area: 950,
    amenities: ['pool', 'wifi'],
    complexName: 'مجمع النخيل',
    unitName: 'شاليه 4',
  });
  assert.equal(saved.capacity, 20);
  assert.equal(saved.bedrooms, 3);
  assert.equal(saved.bathrooms, 4);
  assert.equal(saved.pools, 2);
  assert.equal(saved.parkingSpots, 5);
  assert.equal(saved.area, 950);

  const preserved = metadata({}, saved);
  assert.equal(preserved.bathrooms, 4);
  assert.equal(preserved.pools, 2);
  assert.equal(preserved.parkingSpots, 5);
  assert.equal(preserved.area, 950);
});

test('booking_discovery.metadata rejects negative bathrooms/pools/parkingSpots/area', () => {
  assert.throws(() => metadata({ bathrooms: -1 }));
  assert.throws(() => metadata({ pools: -1 }));
  assert.throws(() => metadata({ parkingSpots: -1 }));
  assert.throws(() => metadata({ area: -5 }));
});
