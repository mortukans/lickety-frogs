#!/usr/bin/env node
/**
 * Replace the 6.7" App Store screenshots for a version with the composed PNGs.
 *   node tools/asc/screenshots.mjs 0.4.9 handoff/07_APP_STORE/screenshots
 *
 * Deletes the existing APP_IPHONE_67 screenshots (ASC copies the previous
 * version's into a new one) and uploads 01..06 in order via the reserve →
 * PUT → commit flow. Images must be 1290x2796 (6.7"). Uses the ASC API key.
 */
import { readFileSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import os from 'node:os';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { asc } from './client.mjs';
const APP_ID = '6850789859';

const ver = process.argv[2];
const dir = process.argv[3] ?? 'handoff/07_APP_STORE/screenshots';
const DISPLAY = 'APP_IPHONE_67';
const FILES = ['01_flick_lick_gulp.png','02_same_color.png','03_five_pads.png','04_300_pictures.png','05_six_worlds.png','06_dress_up.png'];
if (!ver) throw new Error('usage: screenshots.mjs <ver> [dir]');

const v = await asc('GET', `/apps/${APP_ID}/appStoreVersions?filter[versionString]=${ver}&filter[platform]=IOS&limit=1`);
if (!v.data[0]) throw new Error(`no version ${ver}`);
const locs = await asc('GET', `/appStoreVersions/${v.data[0].id}/appStoreVersionLocalizations`);
const loc = locs.data.find((l) => l.attributes.locale === 'en-US') ?? locs.data[0];

const sets = await asc('GET', `/appStoreVersionLocalizations/${loc.id}/appScreenshotSets`);
let set = sets.data.find((s) => s.attributes.screenshotDisplayType === DISPLAY);
if (!set) {
  set = (await asc('POST', '/appScreenshotSets', { data: { type: 'appScreenshotSets', attributes: { screenshotDisplayType: DISPLAY }, relationships: { appStoreVersionLocalization: { data: { type: 'appStoreVersionLocalizations', id: loc.id } } } } })).data;
  console.log('created', DISPLAY, 'set');
}

const old = await asc('GET', `/appScreenshotSets/${set.id}/appScreenshots`);
for (const s of old.data) { await asc('DELETE', `/appScreenshots/${s.id}`); console.log('deleted old', s.attributes.fileName ?? s.id); }

const ids = [];
for (const name of FILES) {
  const bytes = readFileSync(path.resolve(dir, name));
  const create = await asc('POST', '/appScreenshots', { data: { type: 'appScreenshots', attributes: { fileName: name, fileSize: bytes.length }, relationships: { appScreenshotSet: { data: { type: 'appScreenshotSets', id: set.id } } } } });
  const sid = create.data.id;
  for (const op of create.data.attributes.uploadOperations) {
    const headers = Object.fromEntries((op.requestHeaders ?? []).map((h) => [h.name, h.value]));
    const chunk = bytes.subarray(op.offset, op.offset + op.length);
    // Node's fetch stalls on Apple's object storage; curl does not.
    const tmp = path.join(os.tmpdir(), 'lf-shot-' + process.pid + '.bin'); writeFileSync(tmp, chunk);
    const code = execFileSync('curl', ['-s', '-m', '300', '--retry', '3', '-o', os.devNull, '-w', '%{http_code}', '-X', op.method, ...Object.entries(headers).flatMap(([k, v]) => ['-H', k + ': ' + v]), '--data-binary', '@' + tmp, op.url]).toString();
    if (code !== '200') throw new Error('upload ' + name + ' ' + code);
  }
  const md5 = createHash('md5').update(bytes).digest('hex');
  await asc('PATCH', `/appScreenshots/${sid}`, { data: { type: 'appScreenshots', id: sid, attributes: { uploaded: true, sourceFileChecksum: md5 } } });
  console.log('uploaded', name, `(${bytes.length} B)`);
  ids.push(sid);
}

await asc('PATCH', `/appScreenshotSets/${set.id}/relationships/appScreenshots`, { data: ids.map((id) => ({ type: 'appScreenshots', id })) });
console.log(`ordered ${ids.length} screenshots in ${DISPLAY}`);
