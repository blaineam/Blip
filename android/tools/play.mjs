#!/usr/bin/env node
// Blip on Google Play, through the Android Publisher API. No dependencies.
//
//   node tools/play.mjs check                      read-only: can this account see the app?
//   node tools/play.mjs listings [--commit]        the store text in play/listings/<language>/
//   node tools/play.mjs bundle <file.aab> [--commit]   upload to internal testing, as a draft
//
// PLAY_SERVICE_ACCOUNT_JSON holds the service account's key (JSON). Every change is made inside
// one Play "edit". Without --commit the edit is validated and thrown away. Nothing here can
// release to production.
import { createSign } from 'node:crypto';
import { readFile, readdir } from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const PACKAGE = 'com.blainemiller.blip';
const TRACK = 'internal';
const API = 'https://androidpublisher.googleapis.com/androidpublisher/v3';
const UPLOAD = 'https://androidpublisher.googleapis.com/upload/androidpublisher/v3';
const FIELDS = [['title', 'title.txt', 30], ['shortDescription', 'short_description.txt', 80], ['fullDescription', 'full_description.txt', 4000]];

/** play/listings/<language>/*.txt → [{ language, title, shortDescription, fullDescription }]. */
export async function readListings(dir) {
  const languages = (await readdir(dir, { withFileTypes: true })).filter((e) => e.isDirectory()).map((e) => e.name).sort();
  if (!languages.includes('en-US')) throw new Error(`no en-US listing in ${dir}`);
  const problems = [];
  const listings = [];
  for (const language of languages) {
    const listing = { language };
    for (const [field, file, limit] of FIELDS) {
      const text = (await readFile(`${dir}/${language}/${file}`, 'utf8').catch(() => '')).trim();
      // Play counts characters, not UTF-16 units.
      const length = [...text].length;
      if (!length) problems.push(`${language}/${file} is missing or empty`);
      if (length > limit) problems.push(`${language}/${file} is ${length} characters; the limit is ${limit}`);
      listing[field] = text;
    }
    listings.push(listing);
  }
  if (problems.length) throw new Error(problems.join('\n'));
  return listings;
}

async function token(account, request) {
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  const uri = 'https://oauth2.googleapis.com/token';
  const unsigned = `${encode({ alg: 'RS256', typ: 'JWT' })}.${encode({ iss: account.client_email, scope: 'https://www.googleapis.com/auth/androidpublisher', aud: uri, iat: now, exp: now + 600 })}`;
  const signature = createSign('RSA-SHA256').update(unsigned).sign(account.private_key).toString('base64url');
  const response = await request(uri, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${unsigned}.${signature}` }),
  });
  const json = await response.json().catch(() => ({}));
  if (!response.ok || !json.access_token) throw new Error(`sign-in failed: ${response.status} ${json.error_description || json.error || ''}`);
  return json.access_token;
}

/**
 * Runs one command inside an edit. The edit is committed only when `commit` is true and the
 * command changes something; otherwise it is deleted, including after a failure.
 */
export async function run({ command, commit = false, aab, listingsDir, account, request = fetch, log = console.log }) {
  if (!['check', 'listings', 'bundle'].includes(command)) throw new Error('use: check | listings | bundle <file.aab>');
  // Everything local is read first: bad input must not open an edit.
  const listings = command === 'listings' ? await readListings(listingsDir) : null;
  const bytes = command === 'bundle' ? await readFile(aab) : null;

  const bearer = await token(account, request);
  const call = async (method, url, body, type = 'application/json') => {
    const response = await request(url, {
      method,
      headers: { authorization: `Bearer ${bearer}`, ...(body ? { 'content-type': type } : {}) },
      body: body && type === 'application/json' ? JSON.stringify(body) : body,
    });
    if (response.status === 204) return {};
    const json = await response.json().catch(() => ({}));
    if (!response.ok) throw new Error(`${method} ${url.replace(/^.*\/applications\//, '')} → ${response.status} ${json.error?.message || ''}`);
    return json;
  };
  const app = `${API}/applications/${PACKAGE}`;
  const { id } = await call('POST', `${app}/edits`, {});
  const edit = `${app}/edits/${id}`;
  let committed = false;
  try {
    if (command === 'check') {
      const { listings: live = [] } = await call('GET', `${edit}/listings`);
      const { tracks = [] } = await call('GET', `${edit}/tracks`);
      log(`${PACKAGE}: the service account can read the app.`);
      log(`listing languages: ${live.map((l) => l.language).join(', ') || 'none yet'}`);
      log(`tracks: ${tracks.map((t) => t.track).join(', ') || 'none yet'}`);
      return { committed };
    }
    if (listings) {
      for (const listing of listings) {
        await call('PUT', `${edit}/listings/${listing.language}`, listing);
        log(`listing ${listing.language}`);
      }
    } else {
      const { versionCode } = await call('POST', `${UPLOAD}/applications/${PACKAGE}/edits/${id}/bundles?uploadType=media`, bytes, 'application/octet-stream');
      log(`uploaded version code ${versionCode}`);
      // A draft: someone presses the release button in Play Console.
      await call('PUT', `${edit}/tracks/${TRACK}`, { track: TRACK, releases: [{ status: 'draft', versionCodes: [String(versionCode)] }] });
    }
    if (commit) {
      await call('POST', `${edit}:commit`);
      committed = true;
      log('committed.');
    } else {
      await call('POST', `${edit}:validate`);
      log('validated only: nothing was changed (use --commit to apply).');
    }
    return { committed };
  } finally {
    if (!committed) await call('DELETE', edit).catch(() => {});
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const args = process.argv.slice(2);
  const commit = args.includes('--commit');
  const [command, aab] = args.filter((a) => a !== '--commit');
  try {
    const raw = process.env.PLAY_SERVICE_ACCOUNT_JSON;
    if (!raw) throw new Error('set PLAY_SERVICE_ACCOUNT_JSON to the service account key');
    let account;
    try { account = JSON.parse(raw); } catch { throw new Error('PLAY_SERVICE_ACCOUNT_JSON is not JSON'); }
    await run({ command, commit, aab, account, listingsDir: fileURLToPath(new URL('../play/listings', import.meta.url)) });
  } catch (error) {
    console.error(`play: ${error.message}`);
    process.exit(1);
  }
}
