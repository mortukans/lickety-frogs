// Creates the Lickety Frogs one-time purchases (Remove Ads Forever, 3 coin bundles) in App Store Connect (MONETIZATION.md §4).
// Review screenshot: put the real app's shop screen at design-review/store/review-shop.jpg (skipped while missing).
// Idempotent: re-running skips whatever already exists.   node tools/asc/iaps.mjs
// Base territory Latvia, Apple's equalised price elsewhere.
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import os from 'node:os';
import { createHash } from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { asc } from './client.mjs';

const APP = '6850789859';
const here = path.dirname(fileURLToPath(import.meta.url));
const SHOP_SHOT = path.join(here, '..', '..', 'design-review', 'store', 'review-shop.jpg');
const NOTE = 'Remove Ads Forever: tap "No ads" on Home (below the No-Ads Pass plans); restore on that screen and in Settings. ' +
  'Coins: tab "Shop". Coins buy boosters and hats. There are no loot boxes or random paid items. Every level can be finished without paying.';
const ITEMS = [
  { productId: 'lv.licketyfrogs.app.removeads.forever', name: 'Remove Ads Forever', type: 'NON_CONSUMABLE', price: '7.99',
    title: 'Remove Ads Forever', desc: 'No banners, no ads between levels. One time.' },
  { productId: 'lv.licketyfrogs.app.coins.small', name: 'Pocket of Coins (1,200)', type: 'CONSUMABLE', price: '1.99',
    title: 'Pocket of Coins', desc: '1,200 coins for boosters and hats' },
  { productId: 'lv.licketyfrogs.app.coins.medium', name: 'Sack of Coins (3,600)', type: 'CONSUMABLE', price: '4.99',
    title: 'Sack of Coins', desc: '3,600 coins for boosters and hats' },
  { productId: 'lv.licketyfrogs.app.coins.large', name: 'Chest of Coins (9,000)', type: 'CONSUMABLE', price: '9.99',
    title: 'Chest of Coins', desc: '9,000 coins for boosters and hats' },
];

async function all(p) {
  const out = []; let next = p;
  while (next) {
    const r = await asc('GET', next);
    out.push(...r.data);
    next = r.links?.next ? r.links.next.replace('https://api.appstoreconnect.apple.com/v1', '').replace('https://api.appstoreconnect.apple.com', '') : null;
  }
  return out;
}
const territories = (await all('/territories?limit=200')).map(t => t.id);
const existing = await all(`/apps/${APP}/inAppPurchasesV2?limit=200`);

for (const it of ITEMS) {
  let iap = existing.find(x => x.attributes.productId === it.productId);
  if (!iap) {
    iap = (await asc('POST', '/v2/inAppPurchases', { data: { type: 'inAppPurchases',
      attributes: { name: it.name, productId: it.productId, inAppPurchaseType: it.type, reviewNote: NOTE, familySharable: false },
      relationships: { app: { data: { type: 'apps', id: APP } } } } })).data;
    console.log(it.productId, 'created', iap.id);
  }
  const locs = await all(`/v2/inAppPurchases/${iap.id}/inAppPurchaseLocalizations`);
  if (!locs.some(l => l.attributes.locale === 'en-US')) {
    await asc('POST', '/inAppPurchaseLocalizations', { data: { type: 'inAppPurchaseLocalizations',
      attributes: { locale: 'en-US', name: it.title, description: it.desc }, relationships: { inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iap.id } } } } });
    console.log(it.productId, 'localization added');
  }
  try {
    await asc('POST', '/inAppPurchaseAvailabilities', { data: { type: 'inAppPurchaseAvailabilities', attributes: { availableInNewTerritories: true },
      relationships: { inAppPurchase: { data: { type: 'inAppPurchases', id: iap.id } },
        availableTerritories: { data: territories.map(id => ({ type: 'territories', id })) } } } });
    console.log(it.productId, 'available in', territories.length, 'territories');
  } catch (e) { console.log(it.productId, 'availability:', e.message.slice(0, 160)); }
  let hasPrice = false;
  try { hasPrice = (await asc('GET', `/inAppPurchasePriceSchedules/${iap.id}/manualPrices?limit=1`)).data.length > 0; } catch { /* none */ }
  if (!hasPrice) {
    const points = await all(`/v2/inAppPurchases/${iap.id}/pricePoints?filter[territory]=LVA&limit=200`);
    const base = points.find(x => x.attributes.customerPrice === it.price);
    if (!base) throw new Error(`no LVA price point ${it.price}`);
    await asc('POST', '/inAppPurchasePriceSchedules', { data: { type: 'inAppPurchasePriceSchedules', relationships: {
        inAppPurchase: { data: { type: 'inAppPurchases', id: iap.id } },
        baseTerritory: { data: { type: 'territories', id: 'LVA' } },
        manualPrices: { data: [{ type: 'inAppPurchasePrices', id: '${p0}' }] } } },
      included: [{ type: 'inAppPurchasePrices', id: '${p0}', attributes: { startDate: null },
        relationships: { inAppPurchasePricePoint: { data: { type: 'inAppPurchasePricePoints', id: base.id } } } }] });
    console.log(it.productId, 'price €' + it.price, '(base Latvia, equalised elsewhere)');
  }
  let shot = null;
  try { shot = (await asc('GET', `/v2/inAppPurchases/${iap.id}/appStoreReviewScreenshot`)).data; } catch { /* none */ }
  if (shot && shot.attributes?.assetDeliveryState?.state !== 'COMPLETE') {
    console.log(it.productId, 'review screenshot state', shot.attributes?.assetDeliveryState?.state, '→ re-uploading');
    await asc('DELETE', `/inAppPurchaseAppStoreReviewScreenshots/${shot.id}`); shot = null;
  }
  if (!shot && !existsSync(SHOP_SHOT)) console.log(it.productId, 'review screenshot: none yet (needs', SHOP_SHOT, ')');
  else if (!shot) {
    const bytes = readFileSync(SHOP_SHOT);
    const res = (await asc('POST', '/inAppPurchaseAppStoreReviewScreenshots', { data: { type: 'inAppPurchaseAppStoreReviewScreenshots',
      attributes: { fileName: 'shop.jpg', fileSize: bytes.length }, relationships: { inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iap.id } } } } })).data;
    for (const op of res.attributes.uploadOperations) {
      const body = bytes.subarray(op.offset, op.offset + op.length);
      // Node's fetch stalls on Apple's object storage; curl does not.
      const tmp = path.join(os.tmpdir(), `asc-chunk-${process.pid}.bin`);
      writeFileSync(tmp, body);
      const hdrs = op.requestHeaders.flatMap(h => ['-H', `${h.name}: ${h.value}`]);
      const code = execFileSync('curl', ['-s', '-m', '300', '--retry', '3', '-o', os.devNull, '-w', '%{http_code}', '-X', op.method, ...hdrs, '--data-binary', '@' + tmp, op.url]).toString();
      if (code !== '200') throw new Error('upload ' + code);
    }
    await asc('PATCH', `/inAppPurchaseAppStoreReviewScreenshots/${res.id}`, { data: { type: 'inAppPurchaseAppStoreReviewScreenshots', id: res.id,
      attributes: { uploaded: true, sourceFileChecksum: createHash('md5').update(bytes).digest('hex') } } });
    console.log(it.productId, 'review screenshot uploaded');
  }
  console.log(it.productId, 'state', (await asc('GET', `/v2/inAppPurchases/${iap.id}`)).data.attributes.state);
}
