// The game itself is free (base USA, everywhere).   node tools/asc/free.mjs
import { asc } from './client.mjs';
const APP = '6850789859';
const free = (await asc('GET', `/apps/${APP}/appPricePoints?filter[territory]=USA&limit=1`)).data[0];
if (Number(free.attributes.customerPrice) !== 0) throw new Error('not the free price: ' + free.attributes.customerPrice);
await asc('POST', '/appPriceSchedules', { data: { type: 'appPriceSchedules', relationships: {
    app: { data: { type: 'apps', id: APP } }, baseTerritory: { data: { type: 'territories', id: 'USA' } },
    manualPrices: { data: [{ type: 'appPrices', id: '${p0}' }] } } },
  included: [{ type: 'appPrices', id: '${p0}', attributes: { startDate: null },
    relationships: { appPricePoint: { data: { type: 'appPricePoints', id: free.id } } } }] });
const p = await asc('GET', `/appPriceSchedules/${APP}/manualPrices?include=appPricePoint&limit=1`);
console.log('price now', p.included?.[0]?.attributes.customerPrice);
