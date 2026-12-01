// node --test tools/play.test.mjs — no network: Google is a stand-in that records requests.
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { mkdtemp, mkdir, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { readListings, run } from './play.mjs';

const listingsDir = fileURLToPath(new URL('../play/listings', import.meta.url));
const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } });
const account = { client_email: 'test@example.com', private_key: privateKey };

function google(failOn) {
  const calls = [];
  const request = async (url, options) => {
    const call = `${options.method} ${url.replace(/^https:\/\/[^/]+/, '')}`;
    calls.push({ call, body: options.body });
    if (failOn && call.includes(failOn)) return { ok: false, status: 403, json: async () => ({ error: { message: 'no' } }) };
    return { ok: true, status: 200, json: async () => ({ access_token: 't', id: 'E1', versionCode: 2010061 }) };
  };
  return { calls, request, names: () => calls.map((c) => c.call) };
}
const quiet = () => {};

test('the store text is complete, in nine languages, within Play’s limits', async () => {
  const listings = await readListings(listingsDir);
  assert.equal(listings.length, 9);
});

test('over-long or missing text is refused', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'listing-'));
  await mkdir(join(dir, 'en-US'));
  await writeFile(join(dir, 'en-US', 'title.txt'), 'x'.repeat(31));
  await assert.rejects(readListings(dir), /limit is 30[\s\S]*short_description\.txt is missing/);
});

test('check only reads, and throws its edit away', async () => {
  const g = google();
  await run({ command: 'check', account, request: g.request, log: quiet });
  assert.ok(g.names().every((c) => c.startsWith('GET') || c === 'POST /token' || c.endsWith('/edits') || c.startsWith('DELETE')));
  assert.ok(g.names().at(-1).startsWith('DELETE'));
});

test('listings are only validated unless committing', async () => {
  const g = google();
  const result = await run({ command: 'listings', listingsDir, account, request: g.request, log: quiet });
  assert.equal(result.committed, false);
  assert.equal(g.names().filter((c) => c.startsWith('PUT')).length, 9);
  assert.ok(g.names().some((c) => c.endsWith(':validate')));
  assert.ok(!g.names().some((c) => c.endsWith(':commit')));
  assert.ok(g.names().at(-1).startsWith('DELETE'));
});

test('a bundle goes to internal testing as a draft, never to production', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'aab-'));
  await writeFile(join(dir, 'a.aab'), 'bytes');
  const g = google();
  await run({ command: 'bundle', aab: join(dir, 'a.aab'), commit: true, account, request: g.request, log: quiet });
  const track = g.calls.find((c) => c.call.includes('/tracks/'));
  assert.ok(track.call.endsWith('/tracks/internal'));
  assert.deepEqual(JSON.parse(track.body).releases, [{ status: 'draft', versionCodes: ['2010061'] }]);
  assert.ok(g.names().at(-1).endsWith(':commit'));
  assert.ok(!g.names().some((c) => c.includes('production')));
});

test('a failed change is never committed and its edit is deleted', async () => {
  const g = google('/listings/fr-FR');
  await assert.rejects(run({ command: 'listings', listingsDir, commit: true, account, request: g.request, log: quiet }), /403 no/);
  assert.ok(!g.names().some((c) => c.endsWith(':commit')));
  assert.ok(g.names().at(-1).startsWith('DELETE'));
});
