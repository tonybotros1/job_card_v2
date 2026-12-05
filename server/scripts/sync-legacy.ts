// Copies new, changed, finished and deleted cards (with their photos) from the
// old app into this system, automatically, until the switch.
//
//   node dist/scripts/sync-legacy.js                 keeps running: a quick pass every 5 minutes, a full one each night
//   node dist/scripts/sync-legacy.js --once          one quick pass
//   node dist/scripts/sync-legacy.js --once --full   one full pass
//   node dist/scripts/sync-legacy.js --once --full --dry-run     shows what a full pass would do, changes nothing
//   node dist/scripts/sync-legacy.js --status        when it last ran
//
// Needs LEGACY_READER_FILE (key of the read-only account for the old database).
// LEGACY_PHOTO_LIST names the list of photo files that existed when the data was moved.
import { config } from '../src/config.js';
import { closeDb, connectDb } from '../src/db.js';
import { loadServiceAccount } from '../src/google/auth.js';
import { OldDatabase } from '../src/legacy/firestore.js';
import { photoExistsFrom, recordSyncError, syncOnce, syncState, type SyncResult } from '../src/legacy/sync.js';

const has = (flag: string) => process.argv.includes(flag);
const QUICK_EVERY_MS = 5 * 60_000;
const FULL_EVERY_MS = 20 * 3_600_000;
/** The full pass runs in the small hours, Dubai time. */
const FULL_HOURS = [2, 3, 4];

const stamp = () => new Date().toISOString().slice(0, 16).replace('T', ' ');
function report(result: SyncResult): string {
  const { stats, photos } = result;
  const parts = [
    `${stats.added} new`,
    `${stats.refreshed} changed`,
    `${stats.removed} removed`,
    stats.keptAsEdited ? `${stats.keptAsEdited} left alone (edited here)` : '',
    stats.removalsHeldBack ? `${stats.removalsHeldBack} missing cards NOT removed (too many at once, check by hand)` : '',
    photos.copied || photos.failed ? `photos: ${photos.copied} copied, ${photos.failed} failed` : '',
    `${result.reads} reads`,
  ].filter(Boolean);
  return `${stamp()} ${result.mode} pass: ${parts.join(', ')}`;
}

await connectDb();

if (has('--status')) {
  const state = await syncState();
  console.log(state ? JSON.stringify({ ...state, _id: undefined }, null, 2) : 'The copy from the old app has not run yet.');
  await closeDb();
  process.exit(0);
}

const account = await loadServiceAccount(config.legacyReaderFile, 'The copy from the old app');
if (!account) {
  console.error('LEGACY_READER_FILE is not set or cannot be read: nothing to do.');
  await closeDb();
  process.exit(1);
}
const old = new OldDatabase(account);
const photoExists = await photoExistsFrom(config.legacyPhotoList);
if (!photoExists) console.warn('No list of existing photo files: every photo link of the old app is kept.');

if (has('--once')) {
  const result = await syncOnce(old, { mode: has('--full') ? 'full' : 'quick', photoExists, dryRun: has('--dry-run') });
  console.log(report(result) + (has('--dry-run') ? '  (dry run: nothing was changed)' : ''));
  console.log(JSON.stringify(result.stats));
  await closeDb();
  process.exit(0);
}

console.log(`${stamp()} Copying from the old app into ${config.mongoDb}: quick pass every ${QUICK_EVERY_MS / 60_000} minutes, full pass nightly.`);
let quiet = 0;
for (;;) {
  try {
    const state = await syncState();
    const dubaiHour = new Date(Date.now() + 4 * 3_600_000).getUTCHours();
    const fullDue = !state?.lastFullAt || Date.now() - state.lastFullAt.getTime() > FULL_EVERY_MS;
    const mode = fullDue && (FULL_HOURS.includes(dubaiHour) || !state?.lastFullAt) ? 'full' : 'quick';
    const result = await syncOnce(old, { mode, photoExists });
    const { stats, photos } = result;
    const busy = stats.added + stats.refreshed + stats.removed + stats.removalsHeldBack + photos.copied + photos.failed > 0;
    // A line when something happened, when it was a full pass, and once an hour otherwise.
    quiet = busy || result.mode === 'full' ? 0 : quiet + 1;
    if (quiet === 0 || quiet % 12 === 0) console.log(report(result));
  } catch (error) {
    console.error(`${stamp()} pass failed: ${(error as Error).message}`);
    await recordSyncError(error).catch(() => {});
  }
  await new Promise((resolve) => setTimeout(resolve, QUICK_EVERY_MS));
}
