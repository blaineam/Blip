// node --test tools/play.test.mjs — no network: Google is a stand-in that records requests.
import assert from 'node:assert/strict';
import { createHash, generateKeyPairSync } from 'node:crypto';
import { cp, mkdtemp, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { imageInfo, readImages, readListings, run } from './play.mjs';

const playDir = fileURLToPath(new URL('../play', import.meta.url));
const listingsDir = join(playDir, 'listings');
const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } });
const account = { client_email: 'test@example.com', private_key: privateKey };

function google(failOn) {
  const calls = [];
  const request = async (url, options) => {
    const call = `${options.method} ${url.replace(/^https:\/\/[^/]+/, '')}`;
    calls.push({ call, body: options.body, headers: options.headers });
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

test('the store text names no paid version and nothing the Play edition leaves out', async () => {
  const absent = /\bPro\b|licen[cs]e key|purchase|upgrade|unlock|traceroute|트레이스라우트|路由追踪|iperf3|DB-IP|shortcut|snapshot/i;
  for (const { language, title, shortDescription, fullDescription } of await readListings(listingsDir)) {
    const hit = [title, shortDescription, fullDescription].join('\n').match(absent);
    assert.equal(hit, null, `${language}: "${hit}"`);
  }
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

test('a bundle goes to closed testing as a draft, never to production or internal', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'aab-'));
  await writeFile(join(dir, 'a.aab'), 'bytes');
  const g = google();
  await run({ command: 'bundle', aab: join(dir, 'a.aab'), commit: true, account, request: g.request, log: quiet });
  const track = g.calls.find((c) => c.call.includes('/tracks/'));
  assert.ok(track.call.endsWith('/tracks/alpha'));
  assert.deepEqual(JSON.parse(track.body).releases, [{ status: 'draft', versionCodes: ['2010061'] }]);
  assert.ok(g.names().at(-1).endsWith(':commit'));
  assert.ok(!g.names().some((c) => c.includes('production')));
});

test('a release tag makes the bundle live, and reaches production only when it is named', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'aab-'));
  await writeFile(join(dir, 'a.aab'), 'bytes');
  const go = async (opts) => { const g = google(); await run({ command: 'bundle', aab: join(dir, 'a.aab'), commit: true, account, request: g.request, log: quiet, ...opts }); return g.calls.filter((c) => c.call.includes('/tracks/')); };
  const rc = await go({ release: true, tracks: ['alpha'] });
  assert.deepEqual(rc.map((c) => c.call.split('/').at(-1)), ['alpha']);
  assert.equal(JSON.parse(rc[0].body).releases[0].status, 'completed');
  const plain = await go({ release: true, tracks: ['alpha', 'production'] });
  assert.deepEqual(plain.map((c) => c.call.split('/').at(-1)), ['alpha', 'production']);
  const none = google();
  await assert.rejects(run({ command: 'bundle', aab: join(dir, 'a.aab'), tracks: ['production'], account, request: none.request, log: quiet }), /needs --release/);
  await assert.rejects(run({ command: 'bundle', aab: join(dir, 'a.aab'), release: true, tracks: ['internal'], account, request: none.request, log: quiet }), /tracks:/);
  assert.equal(none.calls.length, 0);
});

test('a failed change is never committed and its edit is deleted', async () => {
  const g = google('/listings/fr-FR');
  await assert.rejects(run({ command: 'listings', listingsDir, commit: true, account, request: g.request, log: quiet }), /403 no/);
  assert.ok(!g.names().some((c) => c.endsWith(':commit')));
  assert.ok(g.names().at(-1).startsWith('DELETE'));
});

const languages = async () => (await readListings(listingsDir)).map((l) => l.language);
async function copyOfPlay() {
  const dir = await mkdtemp(join(tmpdir(), 'play-'));
  await cp(playDir, dir, { recursive: true });
  return dir;
}

test('every language has an icon, a feature graphic and four screenshots Play accepts', async () => {
  const sets = await readImages(playDir, await languages());
  assert.equal(sets.length, 9);
  for (const { images } of sets) assert.equal(images.phoneScreenshots.length, 4);
  assert.deepEqual(imageInfo(sets[0].images.phoneScreenshots[0].bytes), { type: 'image/jpeg', width: 1440, height: 2560, rgb: true, rgba: false });
});

test('a missing or wrong image is refused before Google is contacted', async () => {
  const dir = await copyOfPlay();
  await rm(join(dir, 'graphics', 'fr-FR', 'feature.png'));
  // The icon (RGB with alpha, 512×512) is not a screenshot.
  await cp(join(dir, 'graphics', 'icon-512.png'), join(dir, 'shots', 'de-DE', '06-icon.png'));
  await writeFile(join(dir, 'shots', 'ja-JP', '01-overview.jpg'), 'not an image');
  const g = google();
  await assert.rejects(run({ command: 'images', playDir: dir, account, request: g.request, log: quiet }), (error) => {
    for (const path of ['graphics/fr-FR/feature.png is missing', 'shots/de-DE/06-icon.png must be', 'shots/ja-JP/01-overview.jpg must be']) assert.ok(error.message.includes(path), path);
    return true;
  });
  assert.deepEqual(g.calls, []);
});

test('images replace each set in file name order, and are only validated unless committing', async () => {
  const g = google();
  const result = await run({ command: 'images', playDir, account, request: g.request, log: quiet });
  assert.equal(result.committed, false);
  const german = g.calls.filter((c) => c.call.includes('/listings/de-DE/phoneScreenshots'));
  assert.equal(german[0].call, 'DELETE /androidpublisher/v3/applications/com.blainemiller.blip/edits/E1/listings/de-DE/phoneScreenshots');
  assert.deepEqual(german.slice(1).map((c) => c.call), Array(4).fill('POST /upload/androidpublisher/v3/applications/com.blainemiller.blip/edits/E1/listings/de-DE/phoneScreenshots?uploadType=media'));
  const names = ['01-overview', '02-bench', '03-storage', '05-memory'];
  for (const [i, name] of names.entries()) assert.ok(german[i + 1].body.equals(await readFile(join(playDir, 'shots', 'de-DE', `${name}.jpg`))), name);
  assert.equal(german[1].headers['content-type'], 'image/jpeg');
  // 9 languages × (icon + feature graphic + 4 screenshots)
  assert.equal(g.names().filter((c) => c.startsWith('POST /upload')).length, 54);
  assert.ok(g.names().some((c) => c.endsWith(':validate')));
  assert.ok(!g.names().some((c) => c.endsWith(':commit')));
  assert.ok(g.names().at(-1).startsWith('DELETE'));
});

test('an image Play reports differently is never committed', async () => {
  const g = google();
  const request = async (url, options) => {
    const response = await g.request(url, options);
    if (!url.includes('?uploadType=media')) return response;
    return { ...response, json: async () => ({ image: { sha256: createHash('sha256').update('other').digest('hex') } }) };
  };
  await assert.rejects(run({ command: 'images', playDir, commit: true, account, request, log: quiet }), /different file/);
  assert.ok(!g.names().some((c) => c.endsWith(':commit')));
  assert.ok(g.names().at(-1).startsWith('DELETE'));
});
