// Development only: two branches and two test accounts in the dev database.
// The password comes from DEV_PASSWORD in .env. Refuses to run in production.
import { ObjectId } from 'mongodb';

import { hashPassword } from '../src/auth/passwords.js';
import { config } from '../src/config.js';
import { closeDb, cols, connectDb } from '../src/db.js';

const password = process.env.DEV_PASSWORD ?? '';
if (config.isProduction || config.mongoDb === 'jobcard' || password.length < 8) {
  console.error('dev-seed needs a development database and DEV_PASSWORD in .env');
  process.exit(1);
}

await connectDb();
const now = new Date();
const branchIds: Record<string, ObjectId> = {};
for (const name of ['Dubai', 'Abu Dhabi']) {
  const existing = await cols.branches.findOne({ name });
  branchIds[name] = existing?._id ?? new ObjectId();
  if (!existing) await cols.branches.insertOne({ _id: branchIds[name]!, name, createdAt: now });
}
const passwordHash = await hashPassword(password);
const accounts = [
  { username: 'devadmin', name: 'Dev Admin', role: 'admin' as const, branchId: null },
  { username: 'devdubai', name: 'Dev Dubai', role: 'staff' as const, branchId: branchIds['Dubai']! },
  { username: 'devabudhabi', name: 'Dev Abu Dhabi', role: 'staff' as const, branchId: branchIds['Abu Dhabi']! },
];
for (const account of accounts) {
  await cols.users.updateOne(
    { username: account.username },
    { $set: { ...account, passwordHash, active: true, updatedAt: now }, $setOnInsert: { _id: new ObjectId(), createdAt: now } },
    { upsert: true },
  );
}
console.log(`Seeded ${config.mongoDb}: branches Dubai, Abu Dhabi; accounts ${accounts.map((a) => a.username).join(', ')}`);
await closeDb();
