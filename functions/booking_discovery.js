const amenities = [
  'pool',
  'playground',
  'gamingRoom',
  'wifi',
  'parking',
  'grill',
  'outdoorSeating',
  'airConditioning',
  'view',
  'heating',
  'kitchen',
  'sauna',
  'jacuzzi',
  'garden',
  'generator',
  'security',
  'accessible',
];
function normalized(value) {
  return String(value || '').toLowerCase().normalize('NFKC').replace(/[\u064B-\u065F\u0670\u0640]/g, '').replace(/[أإآ]/g, 'ا').replace(/ى/g, 'ي');
}
function metadata(data, previous = {}) {
  const result = {};
  for (const key of ['capacity', 'bedrooms', 'bathrooms', 'pools', 'parkingSpots']) {
    const value = data[key] ?? previous[key] ?? 0;
    if (!Number.isSafeInteger(value) || value < 0 || value > 10000) throw Error('سعة أو عدد غرف غير صالح');
    result[key] = value;
  }
  const area = data.area ?? previous.area ?? 0;
  if (!Number.isSafeInteger(area) || area < 0 || area > 1000000) throw Error('مساحة غير صالحة');
  result.area = area;
  result.amenities = data.amenities ?? previous.amenities ?? [];
  if (!Array.isArray(result.amenities)) throw Error('مرافق غير صالحة: يجب إرسال قائمة من المرافق');
  const invalid = result.amenities.filter(x => typeof x !== 'string' || !amenities.includes(x));
  if (invalid.length > 0) throw Error(`مرافق غير صالحة: ${invalid.join(', ')}`);
  if (new Set(result.amenities).size !== result.amenities.length) throw Error('مرافق غير صالحة: توجد مرافق مكررة');
  for (const key of ['complexName', 'unitName']) {
    result[key] = data[key] ?? previous[key] ?? '';
    if (typeof result[key] !== 'string' || result[key].length > 200) throw Error('اسم وحدة غير صالح');
    result[key] = result[key].trim();
  }
  return result;
}
module.exports = {amenities, normalized, metadata};
