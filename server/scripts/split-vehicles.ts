// One-off: cards written before the four-field form hold brand and model
// together ("GMC Sierra") and the year in "model". This splits them into
// brand / model / trim / year. Cards that already have a year field are left
// alone, so it is safe to run again.
//
//   npx tsx --env-file=.env scripts/split-vehicles.ts                       (shows what would change)
//   npx tsx --env-file=.env scripts/split-vehicles.ts --apply --backup <file>
//   npx tsx --env-file=.env scripts/split-vehicles.ts --undo <file>         (puts the saved values back)
//
// The backup holds each card's id with its old brand and model, one per line.
import { createWriteStream, readFileSync } from 'node:fs';

import { ObjectId, type AnyBulkWriteOperation } from 'mongodb';

import { derivedFields } from '../src/cards/text.js';
import { config } from '../src/config.js';
import { closeDb, cols, connectDb } from '../src/db.js';
import type { CardDoc } from '../src/domain.js';
import { CATALOGUE } from '../src/vehicles/catalogue.js';
import { splitLegacyVehicle, vehicleTitle } from '../src/vehicles/split.js';

const arg = (name: string) => {
  const index = process.argv.indexOf(name);
  return index > 0 ? process.argv[index + 1] : undefined;
};
const apply = process.argv.includes('--apply');
const backupFile = arg('--backup');
const undoFile = arg('--undo');
if (apply && !backupFile) {
  console.error('--apply needs --backup <file>, so the old values can be put back');
  process.exit(1);
}

await connectDb();
console.log(`Database ${config.mongoDb}`);

async function write(operations: AnyBulkWriteOperation<CardDoc>[]): Promise<void> {
  for (let i = 0; i < operations.length; i += 500) await cols.cards.bulkWrite(operations.slice(i, i + 500), { ordered: false });
}

if (undoFile) {
  const saved = readFileSync(undoFile, 'utf8').split('\n').filter(Boolean).map((line) => JSON.parse(line) as { id: string; brand: string; model: string });
  const operations: AnyBulkWriteOperation<CardDoc>[] = [];
  for (const row of saved) {
    const card = await cols.cards.findOne({ _id: new ObjectId(row.id) });
    if (!card) continue;
    const restored = { ...card, brand: row.brand, model: row.model, trim: '', year: '' };
    operations.push({
      updateOne: {
        filter: { _id: card._id },
        update: { $set: { brand: row.brand, model: row.model, ...derivedFields(restored) }, $unset: { trim: '', year: '' } },
      },
    });
  }
  await write(operations);
  console.log(`Put back ${operations.length} cards`);
  await closeDb();
  process.exit(0);
}

const backup = apply ? createWriteStream(backupFile!, { flags: 'wx' }) : null;
const operations: AnyBulkWriteOperation<CardDoc>[] = [];
const outcome = { recognised: 0, 'model as typed': 0, 'brand only': 0, 'brand not known': 0 };
const examples = new Map<string, string>();
let total = 0;
let alreadyDone = 0;

for await (const card of cols.cards.find({})) {
  total += 1;
  if (typeof card.year === 'string') {
    alreadyDone += 1;
    continue;
  }
  const vehicle = splitLegacyVehicle(card.brand ?? '', card.model ?? '');
  const models = CATALOGUE[vehicle.brand];
  const kind = !models ? 'brand not known' : !vehicle.model ? 'brand only' : models[vehicle.model] ? 'recognised' : 'model as typed';
  outcome[kind] += 1;
  if (examples.size < 12 || (kind !== 'recognised' && examples.size < 40)) {
    examples.set(`${card.brand} + ${card.model}`, `${vehicle.brand} | ${vehicle.model} | ${vehicle.trim} | ${vehicle.year}  (${vehicleTitle(vehicle)})`);
  }
  backup?.write(JSON.stringify({ id: card._id.toHexString(), brand: card.brand, model: card.model }) + '\n');
  // updatedAt stays as it is: nobody edited the card.
  operations.push({ updateOne: { filter: { _id: card._id }, update: { $set: { ...vehicle, ...derivedFields({ ...card, ...vehicle }) } } } });
}

console.log(`Cards: ${total}; already in four fields: ${alreadyDone}; to split: ${operations.length}`);
console.log(outcome);
for (const [from, to] of examples) console.log(`  ${from}  ->  ${to}`);

if (apply) {
  await new Promise<void>((resolve, reject) => backup!.end((error?: Error | null) => (error ? reject(error) : resolve())));
  await write(operations);
  console.log(`Split ${operations.length} cards. Old values saved in ${backupFile}`);
} else {
  console.log('Nothing was changed (add --apply --backup <file> to do it).');
}
await closeDb();
