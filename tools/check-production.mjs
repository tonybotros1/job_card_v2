// Read-only health check of the live system: signs in with the admin account
// from FIRST-LOGIN.local.md, reads the numbers and a few lists, and times each
// request. Changes nothing and prints no personal data.
//
//   node tools/check-production.mjs
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const notes = readFileSync(path.join(root, 'FIRST-LOGIN.local.md'), 'utf8');
const field = (name) => notes.match(new RegExp(`\\| ${name} \\| (.+?) \\|`))?.[1];
const BASE = `${field('Web portal').replace(/\/$/, '')}/api`;

async function timed(label, run) {
  const started = performance.now();
  const result = await run();
  console.log(`${String(Math.round(performance.now() - started)).padStart(5)} ms  ${label}`);
  return result;
}

const call = async (pathname, { token, body } = {}) => {
  const response = await fetch(BASE + pathname, {
    method: body ? 'POST' : 'GET',
    headers: { ...(token ? { authorization: `Bearer ${token}` } : {}), ...(body ? { 'content-type': 'application/json' } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!response.ok) throw new Error(`${pathname} -> HTTP ${response.status}`);
  return response.json();
};

const session = await timed('sign in', () =>
  call('/auth/login', { body: { username: field('User name'), password: field('Password'), client: 'web', device: 'health check' } }),
);
const token = session.accessToken;
console.log(`          signed in as ${session.user.role}`);

const me = await timed('profile', () => call('/me', { token }));
const stats = await timed('dashboard numbers', () => call('/stats', { token }));
console.log(`          open ${stats.open}, finished ${stats.finished}, today ${stats.receivedToday}, this week ${stats.receivedThisWeek}`);

const finished = await timed('finished cards, first page', () => call('/cards?status=finished', { token }));
console.log(`          ${finished.items.length} cards on the page of ${finished.total}`);
await timed('finished cards, second page', () => call(`/cards?status=finished&cursor=${finished.nextCursor}`, { token }));
const search = await timed('search "tahoe 2017"', () => call('/cards?status=finished&q=tahoe%202017', { token }));
console.log(`          ${search.items.length} matches`);

for (const branch of me.branches) {
  const page = await timed(`first page, ${branch.name}`, () => call(`/cards?status=finished&branch=${branch.id}`, { token }));
  console.log(`          ${page.total} finished cards`);
}

const first = finished.items[0];
const card = await timed('one card with all its photos', () => call(`/cards/${first.id}`, { token }));
const states = { here: 0, thumbnailOnly: 0, elsewhere: 0 };
for (const photo of card.photos) {
  const local = (url) => url.startsWith(field('Web portal').replace(/\/$/, ''));
  if (local(photo.v)) states.here += 1;
  else if (local(photo.t)) states.thumbnailOnly += 1;
  else states.elsewhere += 1;
}
console.log(`          ${card.photos.length} photos: ${states.here} fully here, ${states.thumbnailOnly} thumbnail only, ${states.elsewhere} still at the old address`);

const withCover = finished.items.find((item) => item.cover && item.cover.t.includes('/jobcard/files/'));
if (withCover) {
  const bytes = await timed('one thumbnail', async () => (await (await fetch(withCover.cover.t)).arrayBuffer()).byteLength);
  console.log(`          ${(bytes / 1024).toFixed(1)} KB`);
}
await timed('vehicle history lookup', () => call(`/vehicles/lookup?plate=${encodeURIComponent(first.plate)}`, { token }));
await call('/auth/logout', { token, body: {} });
console.log('Health check finished.');
