// Read-only export of the old Firebase project, run on a PC where the Firebase
// CLI is signed in (`firebase login`). It never writes to Firebase.
//
//   node tools/export-firebase.mjs cards            -> migration-data/cards.jsonl + branches.json
//   node tools/export-firebase.mjs files            -> migration-data/storage-photos.txt (photos that exist)
//   node tools/export-firebase.mjs thumbs <before>  -> migration-data/thumbs/*.jpg for cards
//                                                      created before <before> (YYYY-MM-DD)
//
// The sign-in stays inside the Firebase CLI library; no token is printed or stored.
import { execSync } from 'node:child_process';
import { createWriteStream, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { pipeline } from 'node:stream/promises';
import { fileURLToPath } from 'node:url';

const PROJECT = 'your-firebase-project';
const BUCKET = 'your-firebase-project.appspot.com';
const DOCS = `/v1/projects/${PROJECT}/databases/(default)/documents`;
const OUT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', 'migration-data');

const require = createRequire(import.meta.url);
const npmRoot = execSync('npm root -g', { encoding: 'utf8' }).trim();
const cli = (name) => require(path.join(npmRoot, 'firebase-tools', 'lib', name));

async function signIn() {
  const account = cli('auth').getGlobalDefaultAccount();
  if (!account) throw new Error('The Firebase CLI is not signed in. Run: firebase login');
  await cli('requireAuth').requireAuth({ project: PROJECT, user: account.user, tokens: account.tokens });
  return cli('apiv2').Client;
}

/** Firestore REST value -> plain JSON (timestamps become ISO strings). */
function plain(value) {
  if ('stringValue' in value) return value.stringValue;
  if ('booleanValue' in value) return value.booleanValue;
  if ('integerValue' in value) return Number(value.integerValue);
  if ('doubleValue' in value) return value.doubleValue;
  if ('timestampValue' in value) return value.timestampValue;
  if ('arrayValue' in value) return (value.arrayValue.values ?? []).map(plain);
  if ('mapValue' in value) return fields(value.mapValue.fields ?? {});
  return null;
}
const fields = (map) => Object.fromEntries(Object.entries(map).map(([k, v]) => [k, plain(v)]));

async function exportCards() {
  const Client = await signIn();
  const firestore = new Client({ urlPrefix: 'https://firestore.googleapis.com' });
  mkdirSync(OUT, { recursive: true });

  const users = await firestore.get(`${DOCS}/users`, { queryParams: { pageSize: 100 } });
  const branches = (users.body.documents ?? []).map((doc) => {
    const f = fields(doc.fields ?? {});
    return { name: f.name, legacyUserId: f.user_id };
  });
  writeFileSync(path.join(OUT, 'branches.json'), JSON.stringify(branches, null, 2));

  const out = createWriteStream(path.join(OUT, 'cards.jsonl'));
  let pageToken;
  let count = 0;
  do {
    const page = await firestore.get(`${DOCS}/car_card`, {
      queryParams: { pageSize: 300, ...(pageToken ? { pageToken } : {}) },
    });
    for (const doc of page.body.documents ?? []) {
      out.write(JSON.stringify({ id: doc.name.split('/').pop(), ...fields(doc.fields ?? {}) }) + '\n');
      count += 1;
    }
    pageToken = page.body.nextPageToken;
  } while (pageToken);
  await new Promise((resolve) => out.end(resolve));
  console.log(`Exported ${count} cards and ${branches.length} branches to ${OUT}`);
}

/** Lists the photo files that exist in Storage, so links to deleted files can be dropped. */
async function exportFiles() {
  const Client = await signIn();
  const storage = new Client({ urlPrefix: 'https://storage.googleapis.com' });
  mkdirSync(OUT, { recursive: true });
  const stems = [];
  let pageToken;
  do {
    const page = await storage.get(`/storage/v1/b/${BUCKET}/o`, {
      queryParams: { prefix: 'car_pictures/', delimiter: '/', maxResults: 1000, fields: 'items(name),nextPageToken', ...(pageToken ? { pageToken } : {}) },
    });
    for (const item of page.body.items ?? []) stems.push(item.name.slice('car_pictures/'.length).replace(/\.[^.]+$/, ''));
    pageToken = page.body.nextPageToken;
  } while (pageToken);
  writeFileSync(path.join(OUT, 'storage-photos.txt'), stems.join('\n') + '\n');
  console.log(`Listed ${stems.length} photo files in Storage`);
}

/** File name stem of a photo link: `…/o/car_pictures%2F1791875661752.jpg?…` -> `1791875661752`. */
function stemOf(url) {
  const match = decodeURIComponent(new URL(url).pathname).match(/\/o\/car_pictures\/([^/]+)$/);
  return match ? match[1].replace(/\.[^.]+$/, '') : null;
}

async function exportThumbs(before) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(before ?? '')) throw new Error('Give the cut-off day as YYYY-MM-DD');
  const cardsFile = path.join(OUT, 'cards.jsonl');
  if (!existsSync(cardsFile)) throw new Error('Run "cards" first');
  const Client = await signIn();
  const storage = new Client({ urlPrefix: 'https://storage.googleapis.com' });
  const dir = path.join(OUT, 'thumbs');
  mkdirSync(dir, { recursive: true });

  const existsFile = path.join(OUT, 'storage-photos.txt');
  const exists = existsSync(existsFile) ? new Set(readFileSync(existsFile, 'utf8').split('\n')) : null;
  // Thumbnails of cards older than the cut-off; newer cards get their full photos instead.
  const wanted = [];
  for (const line of readFileSync(cardsFile, 'utf8').split('\n')) {
    if (!line) continue;
    const card = JSON.parse(line);
    if (!card.timestamp || card.timestamp.slice(0, 10) >= before) continue;
    for (const url of card.car_images ?? []) {
      try {
        const stem = stemOf(url);
        if (stem && (!exists || exists.has(stem))) wanted.push(stem);
      } catch {
        // not a storage link
      }
    }
  }

  let done = 0;
  let missing = 0;
  let failed = 0;
  let bytes = 0;
  const queue = wanted.filter((stem) => !existsSync(path.join(dir, `${stem}.jpg`)));
  console.log(`${wanted.length} thumbnails wanted, ${wanted.length - queue.length} already here, ${queue.length} to download`);

  async function worker() {
    for (;;) {
      const stem = queue.pop();
      if (!stem) return;
      const object = encodeURIComponent(`car_pictures/thumbnails/${stem}_600x600.jpg`);
      const target = path.join(dir, `${stem}.jpg`);
      try {
        const res = await storage.request({
          method: 'GET',
          path: `/storage/v1/b/${BUCKET}/o/${object}`,
          queryParams: { alt: 'media' },
          responseType: 'stream',
          resolveOnHTTPError: true,
        });
        if (res.status === 404) {
          missing += 1;
          res.body.resume();
        } else if (res.status !== 200) {
          failed += 1;
          res.body.resume();
        } else {
          const temporary = `${target}.part`;
          const file = createWriteStream(temporary);
          res.body.on('data', (chunk) => (bytes += chunk.length));
          await pipeline(res.body, file);
          (await import('node:fs')).renameSync(temporary, target);
        }
      } catch {
        failed += 1;
      }
      done += 1;
      if (done % 2000 === 0) {
        console.log(`  ${done}/${done + queue.length}  ${(bytes / 1e9).toFixed(2)} GB  missing ${missing}  failed ${failed}`);
      }
    }
  }
  await Promise.all(Array.from({ length: 24 }, worker));
  console.log(`Thumbnails done: ${done} handled, ${(bytes / 1e9).toFixed(2)} GB, ${missing} without a thumbnail, ${failed} failed`);
}

const [command, argument] = process.argv.slice(2);
const run =
  command === 'cards' ? exportCards() : command === 'files' ? exportFiles() : command === 'thumbs' ? exportThumbs(argument) : null;
if (!run) {
  console.error('Usage: node tools/export-firebase.mjs cards | files | thumbs <YYYY-MM-DD>');
  process.exit(1);
}
run.catch((error) => {
  console.error('FAILED:', error.message ?? error);
  process.exit(1);
});
