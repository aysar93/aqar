const { test } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, getApps } = require('firebase-admin/app');
const { amenities, metadata } = require('./booking_discovery');
const { bookingStorageBucket } = require('./booking_storage_bucket');

if (getApps().length === 0) {
  initializeApp({ projectId: 'demo-aqar', storageBucket: 'demo-aqar.appspot.com' });
}

test('booking_discovery accepts empty amenities', () => {
  const res = metadata({ capacity: 4, bedrooms: 2, amenities: [] });
  assert.deepEqual(res.amenities, []);
});

test('booking_discovery accepts every single supported amenity individually', () => {
  assert.equal(amenities.length, 17);
  for (const key of amenities) {
    const res = metadata({ capacity: 2, bedrooms: 1, amenities: [key] });
    assert.deepEqual(res.amenities, [key]);
  }
});

test('booking_discovery accepts multiple valid amenities', () => {
  const selection = ['pool', 'gamingRoom', 'grill', 'outdoorSeating', 'sauna', 'jacuzzi', 'accessible'];
  const res = metadata({ capacity: 10, bedrooms: 3, amenities: selection });
  assert.deepEqual(res.amenities, selection);
});

test('booking_discovery rejects unknown, duplicate, or non-array amenities with clear error', () => {
  assert.throws(() => metadata({ amenities: ['unknown'] }), /مرافق غير صالحة: unknown/);
  assert.throws(() => metadata({ amenities: ['pool', 'bbq'] }), /مرافق غير صالحة: bbq/);
  assert.throws(() => metadata({ amenities: ['pool', 'pool'] }), /مرافق غير صالحة/);
  assert.throws(() => metadata({ amenities: 'pool' }), /مرافق غير صالحة/);
});

test('bookingStorageBucket targets aqar-9f3f9-media-canary for production project', () => {
  const prevProject = process.env.GCLOUD_PROJECT;
  const prevBucket = process.env.MEDIA_STORAGE_BUCKET;
  try {
    delete process.env.MEDIA_STORAGE_BUCKET;
    process.env.GCLOUD_PROJECT = 'aqar-9f3f9';
    assert.equal(bookingStorageBucket().name, 'aqar-9f3f9-media-canary');

    process.env.MEDIA_STORAGE_BUCKET = 'custom-staging-bucket';
    assert.equal(bookingStorageBucket().name, 'custom-staging-bucket');
  } finally {
    if (prevProject === undefined) delete process.env.GCLOUD_PROJECT;
    else process.env.GCLOUD_PROJECT = prevProject;
    if (prevBucket === undefined) delete process.env.MEDIA_STORAGE_BUCKET;
    else process.env.MEDIA_STORAGE_BUCKET = prevBucket;
  }
});
