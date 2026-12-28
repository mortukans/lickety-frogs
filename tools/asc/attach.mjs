// Attach a build to version 1.0 (nothing is submitted).   node tools/asc/attach.mjs <build>
import { asc } from './client.mjs';
const APP = '6850789859', no = process.argv[2];
if (!no) throw new Error('usage: attach.mjs <build>');
const v = (await asc('GET', `/apps/${APP}/appStoreVersions?filter[platform]=IOS&limit=5`)).data.find(x => x.attributes.versionString === '1.0');
const b = (await asc('GET', `/builds?filter[app]=${APP}&filter[version]=${no}&limit=1`)).data[0];
if (b?.attributes.processingState !== 'VALID') throw new Error(`build ${no}: ${b?.attributes.processingState}`);
await asc('PATCH', `/appStoreVersions/${v.id}/relationships/build`, { data: { type: 'builds', id: b.id } });
console.log('version', v.attributes.versionString, v.attributes.appStoreState, 'has build', (await asc('GET', `/appStoreVersions/${v.id}/build`)).data.attributes.version);
