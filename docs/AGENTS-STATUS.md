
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
