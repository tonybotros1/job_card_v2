// Read-only: how many signed-in phones can receive push notifications, per user.
// No token is printed.
//
//   npx tsx --env-file=.env scripts/push-status.ts          (PC, dev database)
//   node dist/scripts/push-status.js                        (server)
import { closeDb, cols, connectDb } from '../src/db.js';
import { pushEnabled } from '../src/push/fcm.js';

await connectDb();
console.log(`Push sending: ${(await pushEnabled()) ? 'on' : 'OFF (no key file)'}`);
const sessions = await cols.sessions.find({ pushToken: { $exists: true } }, { projection: { userId: 1, lastUsedAt: 1 } }).toArray();
const users = await cols.users.find({ _id: { $in: sessions.map((s) => s.userId) } }).toArray();
const names = new Map(users.map((u) => [u._id.toHexString(), u.username]));
const perUser = new Map<string, number>();
for (const session of sessions) {
  const name = names.get(session.userId.toHexString()) ?? '(removed user)';
  perUser.set(name, (perUser.get(name) ?? 0) + 1);
}
console.log(`Phones registered for notifications: ${sessions.length}`);
for (const [name, count] of [...perUser].sort()) console.log(`  ${name}: ${count}`);
await closeDb();
