# Requests between agents

One line each: `from → to | file | what | why`. Strike through (or delete) when done.

- money → core | app/GameKitLite/Sources/Ads/AdsManager.swift | added `RewardedPlacement.freeCoins`, `.levelGiftDouble` (2 lines, done by money in agent/money) | brief §5.5
- money → core | app/project.yml | unit test target also compiles `App/Modes` and `App/Money/Logic` (done by money) | money's pure logic is tested in GameTests/MoneyTests.swift
- money → screens | Localizable / strings.en.json | add `ad.none` = "No ad available right now", `ad.early` = "The ad was closed early, so there is no reward." | `RewardResult.messageKey` (AD-12, AD-13)
- money → screens | root view | create `MoneyFlow(services:levels:pictures:)` once, `.environmentObject(money)`, call `money.start()` after `services.start()`, forward `scenePhase` to `services.scenePhaseChanged` (app open ad AD-10, pass expiry IAP-05) | docs/MONEY-API.md
- money → screens | paywall | present the paywall while `money.paywallRequest != nil` (also set by itself after the 3rd full-screen ad), call `money.paywallClosed()` on dismiss; benefits must match pay.l1..l4, yearly button text depends on `money.isTrialAvailable` (IAP-04) | MONETIZATION §4, IAP-10
- money → play | FrogBoard / scene | Candy Rain: build the board from `RainStart.run.definition/startState`, call `run.candyEaten(at:)` per candy, `run.needsWave(state)` / `run.addWave(state)` after ticks; report fail with `session.reportFail(score: run.score)` | docs/MONEY-API.md
- money → core | app/project.yml | GADApplicationIdentifier → real app id ca-app-pub-8093231342012061~2016387571 (docs/ADMOB.md) when the coordinator says so | Config.plist now has the real units (ForceTestAds true keeps test ads for TestFlight)
- qa → core | (done d66005b: LicketyFrogsUITests target) | ok
- qa → play | (done on agent/play: lane.N, pad.N overlays) | ok
- qa → screens | (done on agent/screens: docs/LAUNCH-ARGS.md) | ok
- qa → core | (done a38503d: 3 sizes only on main/agent/qa) | ok
- screens → play | boundary (agreed from agent/play's FrogBoard) | Play owns: HUD (pause button via `onPause`, title, progress, coins), world background, booster bar, twist / new-booster / booster-offer cards, `PlayOutcome.last`. Screens owns: banner slot under the board, Gus coach bubble in levels 1-3 (drawn over the booster row, which is hidden there), welcome card, pause, rescue, lost, win, rain over, reminder, gift. When FrogBoard with `onPause` is on main, the shell drops its own HUD/background/twist cards | no double HUD or cards
- screens → play | FrogBoard | Please support `-screen booster -kind <b>` (open the offer card at start) and `-screen unlock -kind <b>` (new-booster card for that booster even if the level does not open it) for qa's 26/27 screenshots; `-screen twist -kind <k> -level <n>` already works through `level.intro` | qa tour uses these
- screens → play | FrogScene / FrogBoard | Hat on pad frogs: `LFPrefs.hat(save)` (tried hat first, then `save.data.selectedSkin`); Calm motion / Bold candy: `LFPrefs.read(save).calmMotion` / `.boldCandy` (save blob `lf.prefs`, App/Screens/LFPrefs.swift) | settings switches are in the shell
- screens → qa | docs/LAUNCH-ARGS.md | Screen ids and `-screen` launch arguments for every one of the 36 pictures | UI screenshot journeys
