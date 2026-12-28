// Countries (all except mainland China: game licence) and automatic release after approval.   node tools/asc/release-setup.mjs
import { asc } from './client.mjs';
const APP = '6850789859';
const v2 = async (method, p, body) => asc(method, p, body);
let terr = [], next = '/territories?limit=200';
while (next) { const r = await asc('GET', next); terr.push(...r.data.map(t => t.id)); next = r.links?.next?.replace('https://api.appstoreconnect.apple.com/v1', ''); }
try {
  const r = await v2('POST', '/v2/appAvailabilities', {
    data: { type: 'appAvailabilities', attributes: { availableInNewTerritories: true },
      relationships: { app: { data: { type: 'apps', id: APP } },
        territoryAvailabilities: { data: terr.map((t, i) => ({ type: 'territoryAvailabilities', id: '${t' + i + '}' })) } } },
    included: terr.map((t, i) => ({ type: 'territoryAvailabilities', id: '${t' + i + '}', attributes: { available: t !== 'CHN' },
      relationships: { territory: { data: { type: 'territories', id: t } } } })) });
  console.log('available in', terr.length - (terr.includes('CHN') ? 1 : 0), 'of', terr.length, 'countries, not China mainland', r.data.id);
} catch (e) { console.log('availability', String(e.message).slice(0, 400)); }
const v = (await asc('GET', `/apps/${APP}/appStoreVersions?filter[platform]=IOS&limit=5`)).data.find(x => x.attributes.versionString === '1.0');
const d = await asc('PATCH', `/appStoreVersions/${v.id}`, { data: { type: 'appStoreVersions', id: v.id, attributes: { releaseType: 'AFTER_APPROVAL' } } });
console.log('release', d.data.attributes.releaseType);
