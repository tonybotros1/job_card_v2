import { ObjectId } from 'mongodb';
import { beforeAll, describe, expect, it } from 'vitest';

// The modules under test read their settings at import time.
beforeAll(() => {
  Object.assign(process.env, {
    NODE_ENV: 'test',
    PUBLIC_URL: 'http://localhost:8787',
    FILES_PUBLIC_URL: 'https://files.example/jobcard/files',
    FILES_DIR: './data/test-files',
    MONGODB_URI: 'mongodb://unused',
    MONGODB_DB: 'jobcard_test',
    JWT_SECRET: 'x'.repeat(40),
  });
});

describe('search text', () => {
  it('matches every word, in any order and case', async () => {
    const { searchFilter, searchTextOf } = await import('../src/cards/text.js');
    const text = searchTextOf({
      customerName: 'Ahmed  Ali',
      brand: 'Chevrolet\r',
      model: 'Tahoe 2017',
      plate: 'A/52711',
      receivedOn: '2026-10-12',
      chassis: '1GNSK7KC5HR123456',
      phone: '0501234567',
    });
    expect(text).toBe('ahmed ali chevrolet tahoe 2017 a/52711 2026-10-12 1gnsk7kc5hr123456 0501234567');
    const matches = (query: string) => searchFilter(query).every((f) => new RegExp(f.search.$regex).test(text));
    expect(matches('TAHOE chev')).toBe(true);
    expect(matches('2017 ahmed')).toBe(true);
    expect(matches('a/527')).toBe(true);
    expect(matches('tahoe 2019')).toBe(false);
    expect(searchFilter('   ')).toEqual([]);
  });

  it('treats special characters as plain text', async () => {
    const { searchFilter } = await import('../src/cards/text.js');
    expect(searchFilter('a.b(c')[0]?.search.$regex).toBe('a\\.b\\(c');
  });

  it('builds vehicle keys and ignores placeholders', async () => {
    const { plateKeyOf, vinKeyOf } = await import('../src/cards/text.js');
    expect(plateKeyOf('a / 52711')).toBe('A52711');
    expect(plateKeyOf('0')).toBe('');
    expect(vinKeyOf('1gnsk7kc5hr-123456')).toBe('1GNSK7KC5HR123456');
    expect(vinKeyOf('N/A')).toBe('');
  });
});

describe('old cards', () => {
  const branchId = new ObjectId();
  const url = (name: string) =>
    `https://firebasestorage.googleapis.com/v0/b/x.appspot.com/o/car_pictures%2F${name}.jpg?alt=media&token=t`;

  it('become new cards with their photos still at the old address', async () => {
    const { cardFromLegacy } = await import('../src/legacy/map.js');
    const card = cardFromLegacy(
      {
        id: 'abc',
        status: false,
        timestamp: '2025-08-01T04:55:01.514Z',
        editing_time: '2025-08-02T16:00:11.283Z',
        customer_name: ' Sara ',
        car_brand: 'Nissan Patrol\r',
        car_model: 'Safari',
        plate_number: 'W/97240',
        chassis_number: 'N/A',
        date: '2025-08-01',
        fuel_amount: 140,
        customer_signature: 'https://example.com/s.png',
        car_images: [url('1754024162629'), url('1754024326295'), url('1754024162629')],
      },
      branchId,
    );
    expect(card.legacyId).toBe('abc');
    expect([card.brand, card.model, card.trim, card.year]).toEqual(['Nissan', 'Patrol Safari', '', '']);
    expect(card.open).toBe(false);
    expect(card.stage).toBe('delivered');
    expect(card.stageHistory.map((s) => s.stage)).toEqual(['received', 'delivered']);
    expect(card.fuel).toBe(100);
    expect(card.photoCount).toBe(2); // the duplicate link is dropped
    expect(card.photos[0]).toMatchObject({ state: 'legacy', takenAt: new Date(1754024162629) });
    expect(card.signature).toEqual({ legacyUrl: 'https://example.com/s.png' });
    expect(card.plateKey).toBe('W97240');
    expect(card.vinKey).toBe('');
    expect(card.updatedAt.toISOString()).toBe('2025-08-02T16:00:11.283Z');
  });

  it('keep photos that were already copied', async () => {
    const { cardFromLegacy, legacyPhotoId } = await import('../src/legacy/map.js');
    const copied = { id: legacyPhotoId(url('1')), state: 'ready' as const, key: 'p/2025/08/k', legacyUrl: url('1') };
    const card = cardFromLegacy({ id: 'a', status: true, timestamp: '2025-08-01T00:00:00Z', car_images: [url('1'), url('2')] }, branchId, [copied]);
    expect(card.photos[0]).toBe(copied);
    expect(card.photos[1]?.state).toBe('legacy');
    expect(card.stage).toBe('received');
  });
});

describe('photo addresses', () => {
  it('point at this server only for the sizes that are here', async () => {
    const { photoUrls } = await import('../src/files/storage.js');
    const base = 'https://files.example/jobcard/files/p/2026/12/k';
    expect(photoUrls({ id: '1', state: 'ready', key: 'p/2026/12/k' })).toEqual({ t: `${base}_t.webp`, v: `${base}_v.webp`, o: `${base}_o.jpg` });
    expect(photoUrls({ id: '1', state: 'thumb', key: 'p/2026/12/k', legacyUrl: 'https://old/x' })).toEqual({ t: `${base}_t.webp`, v: 'https://old/x', o: 'https://old/x' });
    expect(photoUrls({ id: '1', state: 'legacy', legacyUrl: 'https://old/x' })).toEqual({ t: 'https://old/x', v: 'https://old/x', o: 'https://old/x' });
  });
});

describe('passwords', () => {
  it('verify only the right one', async () => {
    const { hashPassword, verifyPassword } = await import('../src/auth/passwords.js');
    const hash = await hashPassword('correct horse');
    expect(await verifyPassword('correct horse', hash)).toBe(true);
    expect(await verifyPassword('wrong horse', hash)).toBe(false);
    expect(await verifyPassword('anything', 'not-a-hash')).toBe(false);
  });
});

describe('push notifications', () => {
  it('describes a new card like the old app did', async () => {
    const { newCardMessage } = await import('../src/push/notify.js');
    const _id = new ObjectId();
    expect(newCardMessage({ _id, brand: 'Chevrolet', model: ' Tahoe ', trim: 'LT', year: '2017', plate: 'A 52711' })).toEqual({
      title: 'New card added',
      body: 'Chevrolet Tahoe LT 2017 · A 52711',
      data: { kind: 'new_card', cardId: _id.toHexString() },
    });
    expect(newCardMessage({ _id, brand: 'Kia', model: '', plate: '' }).body).toBe('Kia');
    expect(newCardMessage({ _id, brand: '', model: '', plate: 'B 1' }).body).toBe('B 1');
    expect(newCardMessage({ _id, brand: '', model: '', plate: '' }).body).toBe('A new job card was added');
  });

  it('sends only what Google accepts: text values and the app channel', async () => {
    const { ANDROID_CHANNEL, fcmBody } = await import('../src/push/fcm.js');
    const { message } = fcmBody('device-token', { title: 't', body: 'b', data: { kind: 'new_card', cardId: 'abc' } });
    expect(message.token).toBe('device-token');
    expect(message.android.notification.channel_id).toBe(ANDROID_CHANNEL);
    expect(Object.values(message.data).every((value) => typeof value === 'string')).toBe(true);
    // Keys Google reserves would make it refuse the whole message.
    expect(Object.keys(message.data).some((key) => /^(from|notification|message_type|google|gcm)/.test(key))).toBe(false);
  });
});

describe('password rule', () => {
  it('accepts any length and any characters, but not an empty one', async () => {
    const { passwordProblem } = await import('../src/auth/passwords.js');
    expect(passwordProblem('1')).toBeNull();
    expect(passwordProblem('1234')).toBeNull();
    expect(passwordProblem('abc')).toBeNull();
    expect(passwordProblem('')).toBe('Enter a password');
    expect(passwordProblem('x'.repeat(201))).toBe('The password is too long');
  });
});

describe('vehicles written the old way', () => {
  it('are split into brand, model, trim and year', async () => {
    const { splitLegacyVehicle, vehicleTitle } = await import('../src/vehicles/split.js');
    const split = (brand: string, model = '2018') => {
      const v = splitLegacyVehicle(brand, model);
      return `${v.brand} | ${v.model} | ${v.trim} | ${v.year}`;
    };
    // The usual case: brand and model together, the year in the other field.
    expect(split('GMC Sierra')).toBe('GMC | Sierra |  | 2018');
    expect(split('gmc sierra at4', '2022')).toBe('GMC | Sierra | AT4 | 2022');
    expect(split('Nissan Patrol Safari')).toBe('Nissan | Patrol Safari |  | 2018');
    expect(split('Chevrolet Silverado 2500 HD')).toBe('Chevrolet | Silverado 2500HD |  | 2018');
    expect(split('Range Rover Vogue SE')).toBe('Range Rover | Vogue | SE | 2018');
    expect(split('Dodge Charger R/T')).toBe('Dodge | Charger | R/T | 2018');
    // Spacing and hyphens do not matter.
    expect(split('ford f 150 raptor')).toBe('Ford | F-150 | Raptor | 2018');
    expect(split('Ford-F150')).toBe('Ford | F-150 |  | 2018');
    expect(split('Hyundai Santafe')).toBe('Hyundai | Santa Fe |  | 2018');
    expect(split('Infiniti Q50S')).toBe('Infiniti | Q50 | S | 2018');
    expect(split('Lexus ES350')).toBe('Lexus | ES | 350 | 2018');
    expect(split('Mazda3')).toBe('Mazda | 3 |  | 2018');
    expect(split('MG5')).toBe('MG | 5 |  | 2018');
    // Only the trim was written: the one model that has it.
    expect(split('Mercedes C200')).toBe('Mercedes | C-Class | C 200 | 2018');
    expect(split('mercedes s 500')).toBe('Mercedes | S-Class | S 500 | 2018');
    expect(split('Mercedes G63')).toBe('Mercedes | G-Class | G 63 AMG | 2018');
    expect(split('Mercedes GLE 43')).toBe('Mercedes | GLE | 43 AMG | 2018');
    expect(split('BMW 750 Li')).toBe('BMW | 7 Series | 750Li | 2018');
    expect(split('Porsche Carrera S')).toBe('Porsche | 911 | Carrera S | 2018');
    // A bare number left over from a longer name does not decide the model.
    expect(split('Mercedes 45s')).toBe('Mercedes | 45s |  | 2018');
    // Misspellings staff made, and a missing or misplaced brand.
    expect(split('Chevroleet Tahoe')).toBe('Chevrolet | Tahoe |  | 2018');
    expect(split('Toyota Pardo')).toBe('Toyota | Prado |  | 2018');
    expect(split('Patrol')).toBe('Nissan | Patrol |  | 2018');
    expect(split('Duster Renault')).toBe('Renault | Duster |  | 2018');
    // What is not recognised stays as typed.
    expect(split('GMC Denali')).toBe('GMC | Denali |  | 2018');
    expect(split('Tools box')).toBe('Tools box |  |  | 2018');
    expect(split('Suburban')).toBe('Suburban |  |  | 2018'); // Chevrolet and GMC both have one
    // The year field: "0" and "o" meant "not known".
    expect(split('Toyota Camry', '0')).toBe('Toyota | Camry |  | ');
    expect(split('Toyota Camry', 'oo')).toBe('Toyota | Camry |  | ');
    expect(split('Toyota Camry', '2915')).toBe('Toyota | Camry |  | 2915');
    expect(vehicleTitle(splitLegacyVehicle('gmc sierra denali', '2018'))).toBe('GMC Sierra Denali 2018');
    expect(split('Nissan Patrol', 'Safari')).toBe('Nissan | Patrol Safari |  | ');
    expect(split('Nissan Patrol', 'nissan patrol')).toBe('Nissan | Patrol |  | ');
    expect(vehicleTitle({ brand: 'Nissan', model: 'Patrol', trim: '', year: '' })).toBe('Nissan Patrol');
  });

  it('the server has the same catalogue as the app', async () => {
    const { readFileSync } = await import('node:fs');
    const { CATALOGUE } = await import('../src/vehicles/catalogue.js');
    const source = JSON.parse(readFileSync(new URL('../../app/assets/vehicles.json', import.meta.url), 'utf8'));
    expect(CATALOGUE, 'run: node tools/sync-vehicles.mjs').toEqual(source);
  });
});
