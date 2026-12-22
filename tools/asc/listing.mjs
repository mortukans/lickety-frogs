// App Store listing for Lickety Frogs: Color Puzzle 1.0 (idempotent: PATCHes whatever exists).
//   node tools/asc/listing.mjs   → text, categories, age rating, content rights, review details
// URLs are set only when the site answers, so a dead link never goes to review.
import { asc } from './client.mjs';

const APP = '6850789859';
const VERSION = '1.0';
const SITE = 'https://mortukans.github.io/lickety-frogs';
const LOCALE = 'en-US';

const SUBTITLE = 'Lick up candy pixel pictures';
const PROMO = 'A new candy picture every day, the same one for everybody. Keep your streak for seven days and the pond has a gift for you. How fast can your frogs lick it clean?';
const KEYWORDS = 'sort,tongue,pond,relax,offline,brain,match,block,casual,logic,cute,toad,jam,tap,satisfying,gem,sweet';
const DESCRIPTION = `A picture made of candy hangs over the pond. Under it wait very hungry frogs. Tap a frog, watch its tongue snap up every candy of its own color, and clear the whole picture.

It starts easy. Then you notice that there are only five lily pads.

HOW IT WORKS
- Tap the front frog of a line. It hops to a free lily pad.
- It licks candy of its own color from the bottom row. The rest of the picture drops down.
- The number on its belly shows how many candies it can eat. A full frog burps, dives away and frees its pad.
- No matching candy? The frog waits and blocks its pad. Fill all five pads and you are stuck.

So who goes first? That is the whole game, and it is harder to put down than it sounds.

WHAT IS INSIDE
- 300 levels, each one a finished candy picture for your gallery
- 6 worlds, from Lily Pond to Sky Pond
- 12 frogs with their own faces, and hats for all of them
- Iced candy, sleepy frogs, best friends who hop hand in hand, a slow snail and frogs hidden in sacks
- Daily Picture: one new puzzle every day, the same for everyone
- Candy Rain: pictures keep falling until your pond is full
- No timer in normal levels. Plan as long as you like
- Works without internet
- Every candy color has its own shape, with an extra bold setting for color-blind players

GOOD TO KNOW
The game is free and shows ads: a banner from level 6 and full screen ads between levels, never in the middle of one. Some rewards are given for watching an ad, always by your choice. You can remove the ads once and for all, or with the No-Ads Pass.

NO-ADS PASS
The pass removes banners and ads between levels and gives you 3 free hints a day, 100 coins a day and the Gold crown hat.
- Yearly: 19.99 EUR per year after 7 days free. Monthly: 3.99 EUR per month. Prices can differ by country and are shown in the app before you buy.
- Payment is charged to your Apple Account when you confirm, or when the free trial ends.
- The pass renews by itself unless you switch it off at least 24 hours before the end of the current period.
- You can manage or cancel it in your App Store account settings.
- Part of a free trial that you have not used ends when you buy a plan.

Privacy policy: https://mortukans.github.io/lickety-frogs/privacy.html
Terms of use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/

Questions or ideas? Write to us from Settings, Help and contact. Gus reads everything. Slowly.`;


const app = (await asc('GET', `/apps/${APP}`)).data;
const siteUp = await fetch(`${SITE}/privacy.html`).then(r => r.ok).catch(() => false) && await fetch(`${SITE}/`).then(r => r.ok).catch(() => false);
console.log('site reachable:', siteUp);

let ver = (await asc('GET', `/apps/${APP}/appStoreVersions?filter[platform]=IOS&limit=5`)).data.find(v => v.attributes.appStoreState === 'PREPARE_FOR_SUBMISSION');
if (ver.attributes.versionString !== VERSION) {
  ver = (await asc('PATCH', `/appStoreVersions/${ver.id}`, { data: { type: 'appStoreVersions', id: ver.id, attributes: { versionString: VERSION } } })).data;
  console.log('version renamed to', VERSION);
}
await asc('PATCH', `/appStoreVersions/${ver.id}`, { data: { type: 'appStoreVersions', id: ver.id,
  attributes: { copyright: '2026 Mārtiņš Mortukāns', releaseType: 'MANUAL' } } });

const vl = (await asc('GET', `/appStoreVersions/${ver.id}/appStoreVersionLocalizations`)).data.find(l => l.attributes.locale === LOCALE);
const vAttrs = { description: DESCRIPTION, keywords: KEYWORDS, promotionalText: PROMO };
if (siteUp) { vAttrs.supportUrl = `${SITE}/support.html`; vAttrs.marketingUrl = `${SITE}/`; }
await asc('PATCH', `/appStoreVersionLocalizations/${vl.id}`, { data: { type: 'appStoreVersionLocalizations', id: vl.id, attributes: vAttrs } });
console.log('version text set:', KEYWORDS.length, 'keyword chars,', DESCRIPTION.length, 'description chars');

const info = (await asc('GET', `/apps/${APP}/appInfos`)).data.find(i => (i.attributes.appStoreState ?? i.attributes.state) !== 'READY_FOR_DISTRIBUTION');
const il = (await asc('GET', `/appInfos/${info.id}/appInfoLocalizations`)).data.find(l => l.attributes.locale === LOCALE);
const iAttrs = { name: 'Lickety Frogs: Color Puzzle', subtitle: SUBTITLE };
if (siteUp) iAttrs.privacyPolicyUrl = `${SITE}/privacy.html`;
await asc('PATCH', `/appInfoLocalizations/${il.id}`, { data: { type: 'appInfoLocalizations', id: il.id, attributes: iAttrs } });
await asc('PATCH', `/appInfos/${info.id}`, { data: { type: 'appInfos', id: info.id, relationships: {
  primaryCategory: { data: { type: 'appCategories', id: 'GAMES' } },
  primarySubcategoryOne: { data: { type: 'appCategories', id: 'GAMES_PUZZLE' } },
  primarySubcategoryTwo: { data: { type: 'appCategories', id: 'GAMES_CASUAL' } } } } });
console.log('subtitle + categories set (Games › Puzzle, Casual)');

// Age rating (age-rating-and-privacy-answers.md): everything none/no except Advertising = YES (AdMob; Apple rejects a mismatch)
// and profanity/crude humor = infrequent (frogs burp). Aim 9+. New boolean fields (sharedLocation, datingAndRelationships, …) must be non-null.
{
  const decl = (await asc('GET', `/appInfos/${info.id}/ageRatingDeclaration`)).data;
  const skip = ['kidsAgeBand', 'ageRatingOverride', 'ageRatingOverrideV2', 'koreaAgeRatingOverride', 'developerAgeRatingInfoUrl', 'gracRatingClassificationNumber'];
  const BOOLS = ['advertising', 'ageAssurance', 'gambling', 'healthOrWellnessTopics', 'lootBox', 'messagingAndChat', 'parentalControls',
    'socialMedia', 'socialMediaAgeRestricted', 'sharedLocation', 'datingAndRelationships', 'unrestrictedWebAccess', 'userGeneratedContent'];
  const value = (k) => BOOLS.includes(k) ? (k === 'advertising') : (k === 'profanityOrCrudeHumor' ? 'INFREQUENT_OR_MILD' : 'NONE');
  const attrs = Object.fromEntries(Object.keys(decl.attributes).filter(k => !skip.includes(k)).map(k => [k, value(k)]));
  for (let t = 0; t < 40; t++) {
    try { await asc('PATCH', `/ageRatingDeclarations/${decl.id}`, { data: { type: 'ageRatingDeclarations', id: decl.id, attributes: attrs } }); console.log('age rating answered (advertising yes, crude humor infrequent)'); break; }
    catch (e) {
      const bools = [...e.message.matchAll(/attribute '(\w+)'\. Expected a BOOLEAN/g)].map(m => m[1]);
      if (!bools.length) { console.log('age rating:', e.message.slice(0, 400)); break; }
      for (const k of bools) attrs[k] = k === 'advertising';
    }
  }
  const after = (await asc('GET', `/apps/${APP}/appInfos`)).data.find(i => i.id === info.id).attributes.appStoreAgeRating;
  console.log('calculated age rating:', after);
}

try { await asc('PATCH', `/apps/${APP}`, { data: { type: 'apps', id: APP, attributes: { contentRightsDeclaration: 'DOES_NOT_USE_THIRD_PARTY_CONTENT' } } }); console.log('content rights set'); }
catch (e) { console.log('content rights:', e.message.slice(0, 200)); }

const uz = (await asc('GET', '/apps/6816056345/appStoreVersions?limit=1')).data[0];
const contact = (await asc('GET', `/appStoreVersions/${uz.id}/appStoreReviewDetail`)).data.attributes;
const REVIEW_NOTES = `Hello,

Lickety Frogs is an original color puzzle. A picture made of candy hangs over a pond. The player chooses which frog hops to one of five lily pads; the frog licks candies of its own color from the bottom row with its tongue until its belly number reaches zero. Choosing the wrong order fills all pads. All levels, drawings, characters, sounds and texts were made for this game.

No account or sign-in is needed.

How to see everything quickly:
- Tutorial: levels 1 to 3, about 2 minutes. They cannot be lost.
- Tracking request (App Tracking Transparency): appears once, after level 3 and before any ad is loaded. In the EU, UK and Switzerland Google's consent form comes first. If "Allow Apps to Request to Track" is off in iOS Settings, it does not appear. The game works the same after "Ask App Not to Track".
- Ads: the first full screen ad can appear after level 4, always between levels. The banner starts at level 6. There are no ads in the middle of a level and none at launch.
- Rewarded ads: optional. For example "Double coins" on the result screen, or "Rescue" when all pads are full.
- Purchases: Home, "No ads" for the subscription and the one-time purchase. Tab "Shop" for coins.
- Restore purchases: on the "No ads" screen and in Settings.
- What subscribers get: no banners, no interstitials, no app open ads, 3 free hints every day, 100 coins every day and the Gold crown hat.

There are no loot boxes and no paid random items. The booster box always holds 2 of each booster.
The game is for a general audience and is not in the Kids Category.

Contact: ${contact.contactFirstName} ${contact.contactLastName}, ${contact.contactEmail}, ${contact.contactPhone}`;
const rAttrs = { contactFirstName: contact.contactFirstName, contactLastName: contact.contactLastName, contactPhone: contact.contactPhone,
  contactEmail: contact.contactEmail, demoAccountRequired: false, notes: REVIEW_NOTES };
let rd = null;
try { rd = (await asc('GET', `/appStoreVersions/${ver.id}/appStoreReviewDetail`)).data; } catch { /* none yet */ }
if (rd) await asc('PATCH', `/appStoreReviewDetails/${rd.id}`, { data: { type: 'appStoreReviewDetails', id: rd.id, attributes: rAttrs } });
else await asc('POST', '/appStoreReviewDetails', { data: { type: 'appStoreReviewDetails', attributes: rAttrs, relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: ver.id } } } } });
console.log('review details + notes set');
