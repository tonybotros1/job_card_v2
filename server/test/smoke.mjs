// End-to-end check of a running development API: sign-in, cards, photos,
// stages, search, vehicle history, live updates, admin pages and Old data.
//
//   node --env-file=.env test/smoke.mjs          (API started with `npm run dev`)
//
// Uses the dev-seed accounts; everything it creates is deleted again.
import assert from 'node:assert/strict';

import sharp from 'sharp';

const BASE = `http://localhost:${process.env.PORT}/api`;
const password = process.env.DEV_PASSWORD;

async function call(method, path, { token, body, form } = {}) {
  const headers = {};
  if (token) headers.authorization = `Bearer ${token}`;
  if (body) headers['content-type'] = 'application/json';
  const response = await fetch(BASE + path, { method, headers, body: form ?? (body ? JSON.stringify(body) : undefined) });
  const json = await response.json().catch(() => ({}));
  return { status: response.status, json };
}

async function signIn(username) {
  const { status, json } = await call('POST', '/auth/login', { body: { username, password, client: 'web', device: 'smoke test' } });
  assert.equal(status, 200, `sign-in of ${username}`);
  return json;
}

function photoForm(buffer, clientId, takenAt) {
  const form = new FormData();
  form.set('clientId', clientId);
  form.set('takenAt', takenAt);
  form.set('file', new Blob([buffer], { type: 'image/jpeg' }), 'photo.jpg');
  return form;
}

const step = (name) => console.log(`  ✓ ${name}`);

// ---- Sign-in ------------------------------------------------------------------
assert.equal((await call('POST', '/auth/login', { body: { username: 'devdubai', password: 'wrong-password' } })).status, 401);
const dubai = await signIn('devdubai');
const abuDhabi = await signIn('devabudhabi');
const admin = await signIn('devadmin');
assert.equal(dubai.user.branch.name, 'Dubai');
assert.equal((await call('GET', '/cards?status=open')).status, 401);
const refreshed = await call('POST', '/auth/refresh', { body: { refreshToken: dubai.refreshToken } });
assert.equal(refreshed.status, 200);
// The previous refresh token still works for a moment (lost-reply protection).
assert.equal((await call('POST', '/auth/refresh', { body: { refreshToken: dubai.refreshToken } })).status, 200);
const token = refreshed.json.accessToken;
step('sign-in, wrong password refused, refresh with grace');

// ---- Live updates ---------------------------------------------------------------
const events = [];
const socket = new WebSocket(`${BASE.replace('http', 'ws')}/ws?token=${abuDhabi.accessToken}`);
const otherBranchEvents = [];
socket.addEventListener('message', (message) => otherBranchEvents.push(JSON.parse(message.data)));
const adminSocket = new WebSocket(`${BASE.replace('http', 'ws')}/ws?token=${admin.accessToken}`);
adminSocket.addEventListener('message', (message) => events.push(JSON.parse(message.data)));
await new Promise((resolve) => adminSocket.addEventListener('open', resolve));

// ---- Create, idempotent retry ---------------------------------------------------
const clientId = `smoke-${Date.now()}`;
const typed = {
  customerName: '  Smoke   Test ',
  phone: '0500000000',
  brand: 'Chevrolet',
  model: 'Tahoe 2017',
  plate: 'SMK/4711',
  chassis: '1GNSK7KC5HRSMOKE1',
  mileage: '120000',
  color: 'White',
  receivedOn: '2026-12-05',
  comments: 'line one\r\nline two',
  fuel: 40,
  clientId,
};
const created = await call('POST', '/cards', { token, body: typed });
assert.equal(created.status, 201);
const card = created.json;
assert.equal(card.customerName, 'Smoke Test');
assert.equal(card.comments, 'line one\nline two');
assert.equal(card.stage, 'received');
assert.equal(card.createdBy, 'Dev Dubai');
const retry = await call('POST', '/cards', { token, body: typed });
assert.equal(retry.json.id, card.id, 'a retried create returns the same card');
step('create a card, retry does not duplicate it');

// ---- Photos -----------------------------------------------------------------------
const picture = (r, g, b) => sharp({ create: { width: 2400, height: 1600, channels: 3, background: { r, g, b } } }).jpeg().toBuffer();
const [first, second] = await Promise.all([picture(200, 30, 30), picture(30, 30, 200)]);
// Sent out of order on purpose: the later picture first.
const up2 = await call('POST', `/cards/${card.id}/photos`, { token, form: photoForm(second, 'p2', '2026-12-05T08:00:02Z') });
const up1 = await call('POST', `/cards/${card.id}/photos`, { token, form: photoForm(first, 'p1', '2026-12-05T08:00:01Z') });
assert.equal(up1.status, 201);
assert.equal(up2.status, 201);
const again = await call('POST', `/cards/${card.id}/photos`, { token, form: photoForm(first, 'p1', '2026-12-05T08:00:01Z') });
assert.equal(again.json.id, up1.json.id, 'a retried upload returns the stored photo');
assert.equal((await call('POST', `/cards/${card.id}/photos`, { token, form: photoForm(Buffer.from('not a picture'), 'p3', '') })).status, 400);

let full = (await call('GET', `/cards/${card.id}`, { token })).json;
assert.equal(full.photoCount, 2);
assert.deepEqual(full.photos.map((p) => p.id), [up1.json.id, up2.json.id], 'photos are in the order they were taken');
assert.equal(full.photos[0].w, 2400);
assert.ok(full.photos[0].ph.length > 20);
for (const size of ['t', 'v', 'o']) {
  const file = await fetch(full.photos[0][size]);
  assert.equal(file.status, 200, `${size} file is served`);
  const bytes = (await file.arrayBuffer()).byteLength;
  if (size === 't') assert.ok(bytes < 20_000, 'the thumbnail is small');
}
step('photos: three sizes stored, order kept, retries and non-images handled');

// ---- Lists, search, branches --------------------------------------------------------
const list = (await call('GET', '/cards?status=open', { token })).json;
assert.ok(list.total >= 1);
assert.equal(list.items[0].id, card.id);
assert.equal(list.items[0].cover.id, up1.json.id);
const found = (await call('GET', '/cards?status=open&q=TAHOE%20smk', { token })).json;
assert.ok(found.items.some((item) => item.id === card.id));
assert.equal((await call('GET', '/cards?status=open&q=nomatchxyz', { token })).json.items.length, 0);
// Another branch can neither list nor open it; the admin can.
const other = (await call('GET', '/cards?status=open&q=smk', { token: abuDhabi.accessToken })).json;
assert.equal(other.items.length, 0);
assert.equal((await call('GET', `/cards/${card.id}`, { token: abuDhabi.accessToken })).status, 404);
assert.equal((await call('GET', `/cards/${card.id}`, { token: admin.accessToken })).status, 200);
assert.equal((await call('POST', '/cards', { token: admin.accessToken, body: { brand: 'x' } })).status, 400, 'an admin must choose a branch');
step('lists, search and branch separation');

// ---- Edit, stages, history ----------------------------------------------------------
const edited = await call('PATCH', `/cards/${card.id}`, { token, body: { plate: 'SMK/9999', comments: 'updated' } });
assert.equal(edited.json.plate, 'SMK/9999');
assert.ok((await call('GET', '/cards?status=open&q=smk/9999', { token })).json.items.length === 1);
const staged = await call('POST', `/cards/${card.id}/stage`, { token, body: { stage: 'in_repair' } });
assert.equal(staged.json.open, true);
const delivered = await call('POST', `/cards/${card.id}/stage`, { token, body: { stage: 'delivered' } });
assert.equal(delivered.json.open, false);
assert.deepEqual(delivered.json.stageHistory.map((s) => s.stage), ['received', 'in_repair', 'delivered']);
assert.equal(delivered.json.stageHistory[2].by, 'Dev Dubai');
assert.ok((await call('GET', '/cards?status=finished&q=smk', { token })).json.items.length === 1);
const lookup = (await call('GET', '/vehicles/lookup?vin=1gnsk7kc5hr-smoke1', { token })).json;
assert.equal(lookup.latest.customerName, 'Smoke Test');
assert.equal(lookup.visits[0].id, card.id);
const stats = (await call('GET', '/stats', { token })).json;
assert.ok(stats.finished >= 1 && stats.receivedToday >= 1 && stats.recent.length >= 1);
step('edit, stages with history, vehicle lookup, dashboard numbers');

// ---- Signature and video -------------------------------------------------------------
const signature = await sharp({ create: { width: 300, height: 180, channels: 4, background: '#ffffff' } }).png().toBuffer();
const sigForm = new FormData();
sigForm.set('file', new Blob([signature], { type: 'image/png' }), 'signature.png');
assert.equal((await call('POST', `/cards/${card.id}/signature`, { token, form: sigForm })).status, 200);
const videoForm = new FormData();
videoForm.set('file', new Blob([Buffer.alloc(300_000, 7)], { type: 'video/mp4' }), 'clip.mp4');
assert.equal((await call('POST', `/cards/${card.id}/video`, { token, form: videoForm })).status, 200);
full = (await call('GET', `/cards/${card.id}`, { token })).json;
assert.equal((await fetch(full.signatureUrl)).status, 200);
assert.equal((await fetch(full.videoUrl)).status, 200);
step('signature and video stored and served');

// ---- Admin: employees -------------------------------------------------------------------
assert.equal((await call('GET', '/admin/users', { token })).status, 403, 'staff cannot open the admin pages');
const people = (await call('GET', '/admin/users', { token: admin.accessToken })).json;
const dubaiBranch = people.branches.find((b) => b.name === 'Dubai');
const username = `smoke${Date.now()}`;
const made = await call('POST', '/admin/users', {
  token: admin.accessToken,
  body: { username, name: 'Smoke Employee', password: 'smoke-pass-1', role: 'staff', branchId: dubaiBranch.id },
});
assert.equal(made.status, 201);
assert.equal((await call('POST', '/admin/users', { token: admin.accessToken, body: { username, name: 'x', password: 'smoke-pass-1', role: 'staff', branchId: dubaiBranch.id } })).status, 409);
const employee = await call('POST', '/auth/login', { body: { username, password: 'smoke-pass-1' } });
assert.equal(employee.status, 200);
await call('PATCH', `/admin/users/${made.json.id}`, { token: admin.accessToken, body: { active: false } });
assert.equal((await call('POST', '/auth/refresh', { body: { refreshToken: employee.json.refreshToken } })).status, 401, 'a switched-off employee is signed out');
assert.equal((await call('POST', '/auth/login', { body: { username, password: 'smoke-pass-1' } })).status, 401);
const me = (await call('GET', '/me', { token: admin.accessToken })).json;
assert.equal((await call('PATCH', `/admin/users/${me.user.id}`, { token: admin.accessToken, body: { active: false } })).status, 400);
step('admin: add an employee, switch off, cannot lock yourself out');

// ---- Delete, Old data ---------------------------------------------------------------------
await call('DELETE', `/cards/${card.id}/photos/${up2.json.id}`, { token });
assert.equal((await call('DELETE', `/cards/${card.id}`, { token })).status, 200);
assert.equal((await call('GET', `/cards/${card.id}`, { token })).status, 404);
const trash = (await call('GET', '/admin/trash', { token: admin.accessToken })).json;
const mine = trash.items.filter((item) => item.plate === 'SMK/9999');
assert.equal(mine.length, 4, 'two photos, the signature and the video wait in Old data');
assert.equal((await fetch(mine.find((i) => i.kind === 'photo').thumb)).status, 200, 'files are kept until purged');
const purge = await call('POST', '/admin/trash/purge', { token: admin.accessToken, body: { ids: mine.map((i) => i.id) } });
assert.equal(purge.json.deleted, 4);
assert.equal((await fetch(full.photos[0].t)).status, 404, 'purged files are gone');
step('delete card, files wait in Old data, purge removes them');

// ---- Live updates arrived, only where allowed -------------------------------------------------
await new Promise((resolve) => setTimeout(resolve, 300));
const actions = events.filter((e) => e.type === 'card' && e.id === card.id).map((e) => e.action);
assert.ok(actions.includes('created') && actions.includes('updated') && actions.includes('deleted'));
assert.equal(otherBranchEvents.filter((e) => e.type === 'card').length, 0, 'another branch hears nothing');
socket.close();
adminSocket.close();
step('live updates reach the admin, not the other branch');

await call('POST', '/auth/logout', { token });
assert.equal((await call('POST', '/auth/refresh', { body: { refreshToken: refreshed.json.refreshToken } })).status, 401);
step('sign-out ends the session');
console.log('All checks passed.');
