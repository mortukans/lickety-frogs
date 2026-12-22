
## money (branch agent/money, head before this note: c00d2ff) — 2026-12-22
**Done (on branch, not yet on main):** `app/App/Money/Flow/MoneyFlow.swift` (levelEnded → coins/gifts → AdDirector → consent+ATT after L3 → paywall once after 3rd full-screen ad; rewarded: double coins, double gift, free coins, booster, hat try; rescue 2/level, rain Keep going 1/run; boosters/hints; banner; purchases/prices), `app/App/Money/Logic/MoneyRules.swift` (pure rules), `app/App/Modes/CandyRainModel.swift`, `DailyPictureModel.swift`, `app/GameTests/MoneyTests.swift` (payouts, rain score, day number, gifts, rescue, paywall, AD-01..16, IAP-02/03/06/07), `Products.storekit` (1,200/3,600/9,000, monthly rank 2), `Config.plist` (Google TEST units, ForceTestAds true, privacy URL). Hooks: `RewardedPlacement.freeCoins/.levelGiftDouble`, test target compiles `App/Modes` + `App/Money/Logic`. API doc `docs/MONEY-API.md` is on main (3f58739); requests in `docs/REQUESTS.md`.
**CI:** run 51132271823 (commit beb576c, same code before rebase): Build + unit tests ✅ and Release build ✅ (UI step cancelled). Run 51150194025 on c00d2ff still queued (runner shortage).
**Next:** when 51150194025 (or a rerun) is green → `git fetch && git rebase origin/main`, push, green, `git push origin HEAD:main`. Then: screens wires MoneyFlow (see REQUESTS), add `ad.none` / `ad.early` strings; AD-10 debug "pretend 4 h away" switch not done.
**Update 2026-12-22 ~21:00:** merged to main at 1d8fcae (fast-forward) after green run https://github.com/mortukans/lickety-frogs/actions/runs/51153559173 (70 tests, 30 MoneyTests, 0 failures; Release build ✅). Config.plist now has the real AdMob units with ForceTestAds=true. Open: screens wiring of MoneyFlow, `ad.none`/`ad.early` strings, GADApplicationIdentifier (core), AD-10 debug switch.

## qa (agent/qa) — 2026-12-22
- Done: `app/UITests/` on main (59711f1): 36-screen tour (`ScreenCatalog.swift`, names from docs/LAUNCH-ARGS.md),
  M2 levels 1/52/110/201/300 (`m2_level_*.png`), level 1 played by `lane.N` taps (`l1_*.png`), journey Home → 5 tabs →
  level 1 → win → Next → pause → Leave → Home (`journey_*.png`), layout check (`<name>_layout.txt`). Dry run on CI
  51133798790: compiles, runs on 3 sizes.
- Waiting: main run 51174733973 (queued); a review round needs screens + play merged to main.
- Next: review each green main run against handoff/06_SCREENS, log Q-### in docs/QA.md; merge play's
  `PlayFieldShotsTests.swift` with `PlayTests` when it lands (both play level 1; play's uses `play1_*`, qa's `l1_*`).
- Done: `app/UITests/` 36-screen tour (`ScreenCatalog.swift`, names from docs/LAUNCH-ARGS.md), M2 levels 1/52/110/201/300,
  level 1 played by `lane.N` taps, journey Home → tabs → level 1 → win → Next → pause → Leave → Home, layout check
  (ids cut off / in home bar → `<name>_layout.txt`). Compiled and ran on CI run 51133798790 (all 3 sizes, 45 PNGs each);
  failures there are expected, main still had the template shell without `screen.*` ids.
- In progress: run 51150218896 (one-line fix + renamed shots `l1_*`), then fast-forward main.
- Next: once screens/play are on main, review each green main run side by side with handoff/06_SCREENS, log Q-### in docs/QA.md.
  Merge play's `PlayFieldShotsTests.swift` (agent/play) with `PlayTests` after it lands, to avoid running level 1 twice.
## play (branch agent/play) — 2026-12-22 ~20:45
**Done (on agent/play, not yet on main):**
- Full port of play.js into SpriteKit: `app/App/FrogScene.swift`, `FrogBoard.swift`, `FrogTiming.swift`, `app/App/Play/` (PlayArt, PlayLayout, PlayNodes, PlaySound, PlayText).
- M2 layout from `Play.layout()`, bamboo frame, glow strip, lanes with 3 frogs + "+n", pads, booster bar; lanes act on touch down.
- M3 feel: hop squash/arc, whip tongue (19-pt curve, spring middle, sticky tip, candy bulges riding down), belly pop, column fall (g 46, bounce .24), two-tone shards, flash, burp + dive, rings/drops, combo words 12/26/44/66/95 + shake, last-pad ring, worried faces, breathing/blink, intro drop, confetti. Hop now holds back only the hopping frog (play.js hold trick). Sounds with variants/gaps/ducking, haptics.
- M4: gold, ice (whole/cracked), mystery sack, pair links + hearts, sleepy zzz + counter, snail + counter, chain/lock + key; Hint (detached solver, free when no way), Extra pad, Shuffle (detached), Big Lick (select mode, booster spent only after a frog is chosen); rescue = pad + free Big Lick; stars 3/2/1. Tutorial arrow levels 1-3.
- Accessibility overlays `lane.N`, `pad.N`, `booster.<kind>`, `play.board`, VoiceOver labels from `a11y.*`.
- CI run 51136461990 GREEN (build + unit tests + Release, no warnings in play files).

**In progress:** run 51148348015 (rebased on main a38503d, adds `app/UITests/PlayFieldShotsTests.swift` screenshots of levels 1/52/110/201/300 + level 1 played to the end, and `-boardLevel N` DEBUG arg). Was queued at restart.

**Next steps:**
1. When 51148348015 is green: `git push origin HEAD:main` (fast-forward), then look at the ci-output PNGs vs handoff/06_SCREENS.
2. After screens merges LFPlayView: remove FrogBoard's own HUD/background/twist card (shell owns them), set `@EnvironmentObject LFPlayHUD` `progress`/`totalCandies` and `hud.boosterOffer = kind` instead of the in-board offer card.
3. Requests (see below) to screens/core/qa.

**Requests:**
- play → screens | LFPlay.swift handle(.failed) | board reports fail only after its own 1.1 s stuck moment: drop the extra 1.1 s sleep. Wins are reported at once (confetti plays during your 0.85 s wait).
- play → screens | finishWin | gold candies for `levelEnded(.journeyWon(goldCandies:))`: `PlayOutcome.last?.goldCandies` (also share, candiesLeft). Board no longer pays gold coins itself.
- play → screens | rescue card | offer only while `session.revives < game.rescuesPerLevel`; board does pad + free Big Lick on each `revives` change.
- play → screens | new-booster card | board does not grant unlock pieces (money's grantUnlockPiecesIfDue); `FrogBoardModel.showNewBooster(_:)` exists if wanted.
- play → core | PlaySession | optional `goldCandies` field so `PlayOutcome.last` can go.
- play → qa | UITests | merge/move PlayFieldShotsTests.swift as you like; lanes/pads are overlays with hit testing off — tap by coordinate.

**Update 2026-12-22 ~22:55 (play):** merged to main at 9ee9029 (fast-forward). App sources identical to green run https://github.com/mortukans/lickety-frogs/actions/runs/51168283981 (build + unit tests + Release ✅); only UI-test files differ (qa's tests + a one-line fallback in PlayFieldShotsTests). macOS runners were stalled >1 h, so the post-rebase run is main's own run 51188651221 (queued). Screens' branch (4fe81a9) already calls `FrogBoard(..., onPause:)` and reads `PlayOutcome.last`, so no further play change is needed for that integration. Screenshot test on the kit shell did not open the board (tap on "Level 1" missed); after screens lands, qa's `-screen play -level N` path gives the shots.
