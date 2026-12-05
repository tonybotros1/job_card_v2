// Sends a test notification to every phone registered for one user and prints
// what Google answered (no token is printed).
//
//   npx tsx --env-file=.env scripts/push-test.ts <username>     (PC, dev database)
//   node dist/scripts/push-test.js <username>                   (server)
import { closeDb, cols, connectDb } from '../src/db.js';
import { pushEnabled, sendPush } from '../src/push/fcm.js';

const username = process.argv[2]?.toLowerCase();
if (!username) {
  console.error('Usage: push-test <username>');
  process.exit(1);
}

await connectDb();
if (!(await pushEnabled())) {
  console.log('Push is off: FCM_SERVICE_ACCOUNT_FILE is not set or cannot be read.');
} else {
  const user = await cols.users.findOne({ username });
  const sessions = user ? await cols.sessions.find({ userId: user._id, pushToken: { $exists: true } }).toArray() : [];
  console.log(user ? `${username}: ${sessions.length} phone(s) registered` : `No user "${username}"`);
  for (const session of sessions) {
    const result = await sendPush(session.pushToken!, {
      title: 'Job Card',
      body: 'Test notification',
      data: { kind: 'test' },
    });
    console.log(`  phone signed in ${session.createdAt.toISOString().slice(0, 10)}: ${result}`);
  }
}
await closeDb();
