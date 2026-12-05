// Gives older cards a local thumbnail from the thumbnails exported out of the
// old system (tools/export-firebase.mjs thumbs). Their full pictures stay at
// the old address until fetch-legacy-photos is run for that period.
//
//   node dist/scripts/ingest-thumbs.js <folder with <stem>.jpg files> [--concurrency 8]
import { readFile } from 'node:fs/promises';
import path from 'node:path';

import { ObjectId } from 'mongodb';

import { closeDb, cols, connectDb } from '../src/db.js';
import type { PhotoDoc } from '../src/domain.js';
import { makeThumb } from '../src/files/images.js';
import { newKey, PHOTO_SUFFIX, saveFile } from '../src/files/storage.js';
import { legacyStem } from '../src/legacy/map.js';

const folder = process.argv[2];
if (!folder) {
  console.error('Usage: ingest-thumbs <folder>');
  process.exit(1);
}
const flag = process.argv.indexOf('--concurrency');
const concurrency = flag > 0 ? Number(process.argv[flag + 1]) : 8;

await connectDb();

interface Job {
  cardId: ObjectId;
  photo: PhotoDoc;
  file: string;
}
const jobs: Job[] = [];
for await (const card of cols.cards.find({ 'photos.state': 'legacy' }, { projection: { photos: 1 } })) {
  for (const photo of card.photos) {
    const stem = photo.state === 'legacy' && photo.legacyUrl ? legacyStem(photo.legacyUrl) : null;
    if (stem) jobs.push({ cardId: card._id, photo, file: path.join(folder, `${stem}.jpg`) });
  }
}

const total = jobs.length;
let done = 0;
let stored = 0;
let absent = 0;
let unreadable = 0;
console.log(`Photos without a local thumbnail: ${total}`);

await Promise.all(
  Array.from({ length: concurrency }, async () => {
    for (;;) {
      const job = jobs.pop();
      if (!job) return;
      done += 1;
      let data: Buffer;
      try {
        data = await readFile(job.file);
      } catch {
        absent += 1;
        continue;
      }
      try {
        const small = await makeThumb(data);
        const key = newKey('p', job.photo.takenAt ?? new Date());
        await saveFile(key + PHOTO_SUFFIX.thumb, small.thumb);
        const photo: PhotoDoc = { ...job.photo, state: 'thumb', key, ph: small.placeholder, w: small.width, h: small.height };
        await cols.cards.updateOne({ _id: job.cardId }, { $set: { 'photos.$[p]': photo } }, { arrayFilters: [{ 'p.id': photo.id, 'p.state': 'legacy' }] });
        stored += 1;
      } catch {
        unreadable += 1;
      }
      if (done % 5000 === 0) console.log(`  ${done}/${total}  stored ${stored}  no file ${absent}  unreadable ${unreadable}`);
    }
  }),
);
console.log(`Thumbnails: ${stored} stored, ${absent} had no exported file, ${unreadable} unreadable`);
await closeDb();
