#!/usr/bin/env node
// Blip on Google Play, through the Android Publisher API. No dependencies.
//
//   node tools/play.mjs check                      read-only: can this account see the app?
//   node tools/play.mjs listings [--commit]        the store text in play/listings/<language>/
//   node tools/play.mjs images [--commit]          the icon, feature graphics and phone screenshots
//   node tools/play.mjs bundle <file.aab> [--commit]   upload to the closed-testing track, as a draft
//        [--release --track alpha [--track production]]   what a release tag does (android.yml): live on those tracks
//
// PLAY_SERVICE_ACCOUNT_JSON holds the service account's key (JSON). Every change is made inside
// one Play "edit". Without --commit the edit is validated and thrown away. Production is reached
// only when --track production is named together with --release, which android.yml does for a plain
// version tag and never for an -rc.N one.
import { createHash, createSign } from 'node:crypto';
import { readFile, readdir } from 'node:fs/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const PACKAGE = 'com.blainemiller.blip';
// Closed testing, Play's default "Alpha" track. Its testers are the Google group set in Play Console
// (android/PLAY_CLOSED_TESTING.md); internal testing is never touched.
const TRACK = 'alpha';
const TRACKS = [TRACK, 'production'];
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

/** Size and format from a PNG or JPEG header; null for anything else. */
export function imageInfo(bytes) {
  if (bytes.length > 25 && bytes.readUInt32BE(0) === 0x89504e47) {
    const depth = bytes[24];
    const color = bytes[25]; // 2 is RGB, 6 is RGB with alpha
    return { type: 'image/png', width: bytes.readUInt32BE(16), height: bytes.readUInt32BE(20), rgb: depth === 8 && color === 2, rgba: depth === 8 && color === 6 };
  }
  if (bytes[0] !== 0xff || bytes[1] !== 0xd8) return null;
  // Walk the JPEG's segments to the frame header, which holds the size.
  for (let at = 2; at + 9 < bytes.length && bytes[at] === 0xff; at += 2 + bytes.readUInt16BE(at + 2)) {
    if ([0xc0, 0xc1, 0xc2].includes(bytes[at + 1])) {
      return { type: 'image/jpeg', width: bytes.readUInt16BE(at + 7), height: bytes.readUInt16BE(at + 5), rgb: bytes[at + 9] === 3, rgba: false };
    }
  }
  return null;
}

const KB = 1024;
const flat = (i) => i.type === 'image/jpeg' || i.rgb; // Play: "JPEG or 24-bit PNG (no alpha)"
const RULES = {
  icon: { max: 1024 * KB, want: 'a 512×512 32-bit PNG, at most 1 MB', ok: (i) => i.type === 'image/png' && i.rgba && i.width === 512 && i.height === 512 },
  featureGraphic: { max: 15 * 1024 * KB, want: 'a 1024×500 JPEG or PNG without alpha', ok: (i) => flat(i) && i.width === 1024 && i.height === 500 },
  phoneScreenshots: {
    max: 8 * 1024 * KB,
    want: 'a JPEG or PNG without alpha, sides 320–3840, neither more than twice the other, at most 8 MB',
    ok: (i) => flat(i) && Math.min(i.width, i.height) >= 320 && Math.max(i.width, i.height) <= 3840 && Math.max(i.width, i.height) <= 2 * Math.min(i.width, i.height),
  },
};

/**
 * Every listing language's graphics, checked against Play's rules:
 * graphics/icon-512.png, graphics/<language>/feature.png and shots/<language>/ in file name order.
 */
export async function readImages(dir, languages) {
  const problems = [];
  const sets = [];
  const load = async (path, imageType) => {
    const bytes = await readFile(`${dir}/${path}`).catch(() => null);
    if (!bytes) return void problems.push(`${path} is missing`);
    const info = imageInfo(bytes);
    const rule = RULES[imageType];
    if (!info || !rule.ok(info) || bytes.length > rule.max) return void problems.push(`${path} must be ${rule.want}`);
    return { path, bytes, type: info.type };
  };
  const icon = await load('graphics/icon-512.png', 'icon');
  for (const language of languages) {
    const feature = await load(`graphics/${language}/feature.png`, 'featureGraphic');
    const names = (await readdir(`${dir}/shots/${language}`).catch(() => [])).filter((n) => /\.(jpe?g|png)$/i.test(n)).sort();
    if (names.length < 2 || names.length > 8) problems.push(`shots/${language} has ${names.length} screenshots; Play takes 2 to 8`);
    const shots = [];
    for (const name of names) shots.push(await load(`shots/${language}/${name}`, 'phoneScreenshots'));
    sets.push({ language, images: { icon: [icon], featureGraphic: [feature], phoneScreenshots: shots } });
  }
  if (problems.length) throw new Error(problems.join('\n'));
  return sets;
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
export async function run({ command, commit = false, release = false, tracks = [TRACK], aab, listingsDir, playDir, account, request = fetch, log = console.log }) {
  if (!['check', 'listings', 'images', 'bundle'].includes(command)) throw new Error('use: check | listings | images | bundle <file.aab>');
  if (tracks.some((t) => !TRACKS.includes(t))) throw new Error(`tracks: ${TRACKS.join(', ')}`);
  if (tracks.includes('production') && !release) throw new Error('production needs --release');
  // Everything local is read first: bad input must not open an edit.
  const listings = command === 'listings' ? await readListings(listingsDir) : null;
  const bytes = command === 'bundle' ? await readFile(aab) : null;
  const graphics = command === 'images' ? await readImages(playDir, (await readListings(`${playDir}/listings`)).map((l) => l.language)) : null;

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
    } else if (graphics) {
      for (const { language, images } of graphics) {
        for (const [imageType, files] of Object.entries(images)) {
          const path = `applications/${PACKAGE}/edits/${id}/listings/${language}/${imageType}`;
          // Replace the whole set, so running again can't pile up duplicates. Uploads go one
          // at a time, in file name order.
          await call('DELETE', `${API}/${path}`);
          for (const file of files) {
            const { image } = await call('POST', `${UPLOAD}/${path}?uploadType=media`, file.bytes, file.type);
            const want = createHash('sha256').update(file.bytes).digest('hex');
            if (image?.sha256 && image.sha256.toLowerCase() !== want) throw new Error(`${file.path}: Play received a different file`);
          }
        }
        log(`images ${language}: ${images.phoneScreenshots.length} screenshots, feature graphic, icon`);
      }
    } else {
      const { versionCode } = await call('POST', `${UPLOAD}/applications/${PACKAGE}/edits/${id}/bundles?uploadType=media`, bytes, 'application/octet-stream');
      log(`uploaded version code ${versionCode}`);
      // By hand it stays a draft: someone presses the release button in Play Console. A release tag makes it live.
      const status = release ? 'completed' : 'draft';
      for (const track of tracks) {
        await call('PUT', `${edit}/tracks/${track}`, { track, releases: [{ status, versionCodes: [String(versionCode)] }] });
        log(`${track}: ${status}`);
      }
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
  const release = args.includes('--release');
  const tracks = args.flatMap((a, i) => (args[i - 1] === '--track' ? [a] : []));
  const [command, aab] = args.filter((a, i) => !a.startsWith('--') && args[i - 1] !== '--track');
  try {
    const raw = process.env.PLAY_SERVICE_ACCOUNT_JSON;
    if (!raw) throw new Error('set PLAY_SERVICE_ACCOUNT_JSON to the service account key');
    let account;
    try { account = JSON.parse(raw); } catch { throw new Error('PLAY_SERVICE_ACCOUNT_JSON is not JSON'); }
    const playDir = fileURLToPath(new URL('../play', import.meta.url));
    await run({ command, commit, release, ...(tracks.length ? { tracks } : {}), aab, account, playDir, listingsDir: `${playDir}/listings` });
  } catch (error) {
    console.error(`play: ${error.message}`);
    process.exit(1);
  }
}
