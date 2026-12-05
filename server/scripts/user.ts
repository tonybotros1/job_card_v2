// Creates an account, or resets its password, from the command line. Used once
// for the first admin; after that employees are managed on the admin page.
//
//   echo "<password>" | node dist/scripts/user.js <username> "<name>" <admin|staff> ["<branch name>"]
//
// The password is read from standard input so it never appears in a command line.
import { ObjectId } from 'mongodb';

import { hashPassword, passwordProblem } from '../src/auth/passwords.js';
import { endAllSessions } from '../src/auth/tokens.js';
import { closeDb, cols, connectDb } from '../src/db.js';
import { ROLES, type Role } from '../src/domain.js';

const [usernameArg, name, roleArg, branchName] = process.argv.slice(2);
const username = (usernameArg ?? '').trim().toLowerCase();
const role = roleArg as Role;
if (!username || !name || !ROLES.includes(role) || (role === 'staff' && !branchName)) {
  console.error('Usage: user <username> "<name>" <admin|staff> ["<branch name>"]   (password on standard input)');
  process.exit(1);
}

let password = '';
for await (const chunk of process.stdin) password += chunk;
password = password.split(/\r?\n/)[0] ?? '';
const problem = passwordProblem(password);
if (problem) {
  console.error(problem);
  process.exit(1);
}

await connectDb();
let branchId: ObjectId | null = null;
if (role === 'staff') {
  const branch = await cols.branches.findOne({ name: branchName! });
  if (!branch) {
    console.error(`No branch is called "${branchName}"`);
    process.exit(1);
  }
  branchId = branch._id;
}

const now = new Date();
const passwordHash = await hashPassword(password);
const existing = await cols.users.findOne({ username });
if (existing) {
  await cols.users.updateOne({ _id: existing._id }, { $set: { name, role, branchId, passwordHash, active: true, updatedAt: now } });
  await endAllSessions(existing._id);
  console.log(`Updated ${username} (${role})`);
} else {
  await cols.users.insertOne({ _id: new ObjectId(), username, name, role, branchId, passwordHash, active: true, createdAt: now, updatedAt: now });
  console.log(`Created ${username} (${role})`);
}
await closeDb();
