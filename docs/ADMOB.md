# AdMob — Lickety Frogs: Color Puzzle (iOS)

Created 2026-12-22 by the store agent in the owner's AdMob account (publisher `pub-8093231342012061`, same as the other apps).
App added as **not yet listed** (no App Store link yet) → "Requires review". After the app is live: AdMob → App settings →
App store details → Add → link App Store id 6850789859, then app-ads.txt is crawled from the marketing site.

| What | ID |
|---|---|
| App ID (`GADApplicationIdentifier` in Info.plist) | `ca-app-pub-8093231342012061~2016387571` |
| Banner (custom auto refresh 60 s) — "LF Banner" | `ca-app-pub-8093231342012061/3705387112` |
| Interstitial — "LF Interstitial" | `ca-app-pub-8093231342012061/9679255178` |
| Rewarded (amount 1, item `reward`) — "LF Rewarded" | `ca-app-pub-8093231342012061/9200422222` |
| App open — "LF App open" | `ca-app-pub-8093231342012061/5189345827` |

Debug builds and `-preview` keep Google's test IDs; the coordinator swaps these real IDs into Release config.

app-ads.txt (served at https://mortukans.github.io/lickety-frogs/app-ads.txt — must be at the root of the *marketing URL's* domain to verify;
see note in the store report):
```
google.com, pub-8093231342012061, DIRECT, f08c47fec0942fa0
```
