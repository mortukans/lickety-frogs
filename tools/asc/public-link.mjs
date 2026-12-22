// External TestFlight group with a public link, so the owner can share the beta with friends.
// Copies the beta review contact from the owner's Diegs app (same account). If a VALID build exists, adds the newest one
// and submits it for Beta App Review (needed once per build for external testers). With no build it only prepares
// test info, contact and the group, then stops.   node tools/asc/public-link.mjs   (coordinator: run after the first TestFlight upload)
import { asc, BUNDLE_ID } from './client.mjs';
const GROUP = 'Friends';
const DIEGS = '6846501397';
const app = (await asc('GET', `/apps?filter[bundleId]=${BUNDLE_ID}`)).data[0];

// Test information: what to test + feedback email.
const locs = (await asc('GET', `/apps/${app.id}/betaAppLocalizations`)).data;
const diegsLoc = (await asc('GET', `/apps/${DIEGS}/betaAppLocalizations`)).data[0];
const desc = 'Lickety Frogs is a color puzzle: tap a frog, it hops to one of five lily pads and licks candy of its own color from the bottom of a candy picture. Choose the order well or the pads fill up. Please try the first levels, the Daily Picture and the shop, and tell us what felt unfair or confusing.';
if (!locs.length) {
  await asc('POST', '/betaAppLocalizations', { data: { type: 'betaAppLocalizations', attributes: { locale: 'en-US', description: desc, feedbackEmail: diegsLoc?.attributes.feedbackEmail },
    relationships: { app: { data: { type: 'apps', id: app.id } } } } });
  console.log('test information added');
}
// Beta review contact.
const det = (await asc('GET', `/apps/${app.id}/betaAppReviewDetail`)).data;
if (!det.attributes.contactEmail) {
  const src = (await asc('GET', `/apps/${DIEGS}/betaAppReviewDetail`)).data.attributes;
  await asc('PATCH', `/betaAppReviewDetails/${det.id}`, { data: { type: 'betaAppReviewDetails', id: det.id, attributes: {
    contactFirstName: src.contactFirstName, contactLastName: src.contactLastName, contactPhone: src.contactPhone, contactEmail: src.contactEmail,
    demoAccountRequired: false, notes: 'No account needed. The game works offline. Test ads only in TestFlight builds. Tracking request appears after level 3.' } } });
  console.log('review contact added');
}
// External group with a public link.
let g = (await asc('GET', `/apps/${app.id}/betaGroups`)).data.find((x) => x.attributes.name === GROUP);
if (!g) {
  g = (await asc('POST', '/betaGroups', { data: { type: 'betaGroups', attributes: { name: GROUP, publicLinkEnabled: true, publicLinkLimitEnabled: false, feedbackEnabled: true },
    relationships: { app: { data: { type: 'apps', id: app.id } } } } })).data;
  console.log('created group', g.id);
}
// Newest valid build into the group + beta review.
const b = (await asc('GET', `/builds?filter[app]=${app.id}&filter[processingState]=VALID&sort=-uploadedDate&limit=1`)).data[0];
if (!b) {
  g = (await asc('GET', `/betaGroups/${g.id}`)).data;
  console.log('no VALID build yet: group ready, nothing submitted. Public link (works once a build is approved):', g.attributes.publicLink);
  process.exit(0);
}
try { await asc('POST', `/betaGroups/${g.id}/relationships/builds`, { data: [{ type: 'builds', id: b.id }] }); console.log('build', b.attributes.version, 'added'); }
catch (e) { console.log('add build:', e.message.slice(0, 200)); }
try { await asc('POST', '/betaAppReviewSubmissions', { data: { type: 'betaAppReviewSubmissions', relationships: { build: { data: { type: 'builds', id: b.id } } } } }); console.log('submitted for beta review'); }
catch (e) { console.log('review:', e.message.slice(0, 300)); }
g = (await asc('GET', `/betaGroups/${g.id}`)).data;
console.log('public link:', g.attributes.publicLink);
