# Launch arguments (screens agent)

All arguments are read in `app/App/Screens/LFPrefs.swift` (`LFLaunch`) and routed in `LFApp.routeForLaunch()`.

| Argument | Effect |
|---|---|
| `-preview` | Mock ads, no consent, no network config, throw-away save (GameServices `.preview`). Needed for every argument below that changes progress. |
| `-screen <name>` | Opens a screen directly, skips the splash. Names below. Without `-level` the save is set to "level 28 is next", 2 480 coins. |
| `-level <n>` | Progress: levels 1…n-1 are won (3 stars, every 7th 2 stars). Play screens open level n, the map opens at n. |
| `-coins <n>` | Coin balance. |
| `-stars <1-3>` | Stars on the win screen (`-screen win`). |
| `-kind <k>` | For `twist` (gold, ice, mystery, pair, sleepy, snail, key), `unlock`/`booster` (hint, pad, shuffle, lick), `play` (rain, daily). |
| `-plan <year/month>` | For `-screen paywall`. |
| `-world <1-6>` | Gallery world tab. |
| `-step <1-3>` | With `-screen onboarding`: tutorial level 1-3 with Gus' coach bubble, no welcome card. |
| `-mode <rain/daily>` | With `-screen play`: Candy Rain or Daily Picture (same as `-kind`). |
| `-nointro` | No twist / new-booster card before the level. |
| `-skipSplash` | Normal start without the 1.7 s splash wait. |

## Screen names → picture in handoff/06_SCREENS → root accessibility id

| `-screen` | Picture | Root id |
|---|---|---|
| `splash` | 01 | `screen.splash` (stays, does not advance) |
| `onboarding` | 02 | `screen.onboarding` (over level 1) |
| `tutorial1` / `tutorial2` / `tutorial3` | 03-05 | `screen.play` + `coach` |
| `home` | 06 | `screen.home` |
| `map` (+ `-level 28`) | 07 | `screen.map` |
| `play` (+ `-level 52`, `-level 110`, `-level 201`) | 08-11 | `screen.play` |
| `pause` | 12 | `screen.pause` |
| `win` (+ `-level 27 -stars 3`) | 13 | `screen.win` |
| `rescue` (alias `fail`) | 14 | `screen.rescue` |
| `lost` | 15 | `screen.lost` |
| `daily` | 16 | `screen.daily` |
| `rain` | 17 | `screen.rain` |
| `rainplay` (or `play -mode rain`) | 18 | `screen.rainplay` |
| `rainover` | 19 | `screen.rainover` |
| `gallery` | 20 | `screen.gallery` |
| `hats` | 21 | `screen.hats` |
| `shop` | 22 | `screen.shop` |
| `paywall` (+ `-plan year` / `-plan month`) | 23, 24 | `screen.paywall` |
| `settings` | 25 | `screen.settings` |
| `booster` (+ `-kind lick`) | 26 | `screen.booster` |
| `unlock` (+ `-kind shuffle`) | 27 | `screen.unlock` |
| `gift` | 28 | `screen.gift` |
| `twist` (+ `-kind gold` … `key`) | 29-35 | `screen.twist` |
| `ad` | 36 | `screen.ad` |

Other ids: tabs `tab.shop`, `tab.gallery`, `tab.pond`, `tab.map`, `tab.hats`; map pads `pad.<n>`; buttons
`button.play` (home), `button.settings`, `button.daily`, `button.rain`, `button.noads`, `button.coins`, `button.pause`,
`button.resume`, `button.restart`, `button.leave`, `button.next`, `button.double`, `button.rescueAd`, `button.rescueCoins`,
`button.giveup`, `button.retry`, `button.home`, `button.playDaily`, `button.startRain`, `button.claim`, `button.gotit`,
`button.feed`, `button.close`, `button.subscribe`, `button.restore`, `button.removeads`, `plan.year`, `plan.month`,
`button.boosterAd`, `button.boosterCoins`, `button.replay`, `button.closeAd`; toggles `toggle.sound|music|haptics|bold|calm`;
shop `shop.pack.1-3`, `shop.free`, `shop.boosterbox`, `shop.removeads`; hats `hat.<id>.wear|worn|buy|try|pass`;
gallery `gallery.world.<n>`, `gallery.pic.<n>`; HUD `hud.title`, `banner`; `toast`.

Example: `-preview -screen map -level 28`, `-preview -screen twist -kind ice`, `-preview -screen paywall -plan month`.
