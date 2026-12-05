// Brings the cards exported from the old system into the database, from files
// made by tools/export-firebase.mjs. (The automatic copy, scripts/sync-legacy.ts,
// does the same straight from the old database.)
//
//   node dist/scripts/import-legacy.js <folder with cards.jsonl and branches.json>
//
// Safe to run again and again until the switch-over: cards are matched by their
// old id, photos already copied here are kept, and a card somebody has changed
// in the new system is never overwritten.
import { readFile } from 'node:fs/promises';
import path from 'node:path';

import type { ObjectId } from 'mongodb';

import { closeDb, cols, connectDb } from '../src/db.js';
import { importLegacyCards } from '../src/legacy/import.js';
import type { LegacyCard } from '../src/legacy/map.js';

const folder = process.argv[2];
if (!folder) {
  console.error('Usage: import-legacy <folder>');
  process.exit(1);
}

await connectDb();

const branches = JSON.parse(await readFile(path.join(folder, 'branches.json'), 'utf8')) as { name: string; legacyUserId: string }[];

// Photo files that still exist (optional list from the export).
let photoExists: ((stem: string) => boolean) | undefined;
try {
  const stems = new Set((await readFile(path.join(folder, 'storage-photos.txt'), 'utf8')).split('\n').filter(Boolean));
  photoExists = (stem) => stems.has(stem);
  console.log(`Photo files known to exist: ${stems.size}`);
} catch {
  console.log('No storage-photos.txt: every photo link is kept');
}

const cards = (await readFile(path.join(folder, 'cards.jsonl'), 'utf8'))
  .split('\n')
  .filter((line) => line.trim())
  .map((line) => JSON.parse(line) as LegacyCard);
const { stats } = await importLegacyCards(cards, { branches, photoExists, full: true });

const perBranch = await cols.cards
  .aggregate<{ _id: ObjectId; cards: number; open: number; photos: number }>([
    { $group: { _id: '$branchId', cards: { $sum: 1 }, open: { $sum: { $cond: ['$open', 1, 0] } }, photos: { $sum: '$photoCount' } } },
  ])
  .toArray();
const names = new Map((await cols.branches.find().toArray()).map((b) => [b._id.toHexString(), b.name]));

console.log('Import finished:', JSON.stringify(stats));
for (const row of perBranch) {
  console.log(`  ${names.get(row._id.toHexString()) ?? row._id}: ${row.cards} cards (${row.open} open), ${row.photos} photos`);
}
await closeDb();
