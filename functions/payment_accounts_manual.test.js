const { test } = require('node:test');
const assert = require('node:assert/strict');
const f = require('./payment_accounts');

test('validNumber validates qicard, zaincash, and manual phone numbers', () => {
  assert.equal(f.validNumber('qicard', '7066135323'), true);
  assert.equal(f.validNumber('qicard', '123'), false);
  assert.equal(f.validNumber('zaincash', '07701234567'), true);
  assert.equal(f.validNumber('zaincash', '7066135323'), false);
  assert.equal(f.validNumber('manual', '07705554433'), true);
  assert.equal(f.validNumber('manual', '+9647705554433'), true);
  assert.equal(f.validNumber('manual', '12345'), false);
});

test('normalize supports optional manual and rejects invalid enabled manual', () => {
  const withoutManual = f.normalize({
    qicard: { number: '7066135323', enabled: true },
    zaincash: { number: '', enabled: false },
  });
  assert.deepEqual(withoutManual, {
    qicard: { number: '7066135323', enabled: true },
    zaincash: { number: '', enabled: false },
  });

  const withManual = f.normalize({
    qicard: { number: '7066135323', enabled: true },
    zaincash: { number: '07701234567', enabled: true },
    manual: { number: '07705554433', enabled: true },
  });
  assert.deepEqual(withManual.manual, { number: '07705554433', enabled: true });

  assert.throws(() =>
    f.normalize({
      qicard: { number: '7066135323', enabled: true },
      zaincash: { number: '', enabled: false },
      manual: { number: '', enabled: true },
    })
  );
});

test('recipient isolates bookings from manual while allowing manual for subscriptions', () => {
  const config = {
    revision: 3,
    methods: {
      qicard: { number: '7066135323', enabled: true },
      zaincash: { number: '07701234567', enabled: true },
      manual: { number: '07705554433', enabled: true },
    },
  };

  assert.equal(f.available(config).manual, undefined);
  assert.throws(() => f.recipient(config, 'manual', '07705554433', false));
  assert.deepEqual(f.recipient(config, 'manual', '07705554433', true), {
    method: 'manual',
    number: '07705554433',
    revision: 3,
  });
});
