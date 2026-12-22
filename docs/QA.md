# QA log (owner: qa)

Every green run on `main` with screenshots is compared with `handoff/06_SCREENS` and `handoff/01_PROMPTS/10-QA-AGENT.md`.
P1 = crash, unplayable, cut-off UI, wrong rule, missing screen. P2 = annoying, ugly, slow. P3 = polish.
Only what was seen in CI screenshots/logs is reported. "Not tested" is said as such.

## How the UI tests drive the app
UI tests live in `app/UITests/` (target `LicketyFrogsUITests`). They start the app with `-preview -uitest` plus the
arguments of `docs/LAUNCH-ARGS.md` (screens agent). The table of the 36 pictures -> launch arguments -> root id is
`app/UITests/ScreenCatalog.swift`. If a name changes in LAUNCH-ARGS.md, qa changes the catalog, not the app.

| Test | What | Screenshots |
|---|---|---|
| `ScreenTourTests.testEveryScreen` | opens all 36 screens of 06_SCREENS | `01_splash.png` ... `36_ad_placeholder.png` |
| `PlayTests.testM2Levels` | levels 1, 52, 110, 201, 300 | `m2_level_001.png` ... `m2_level_300.png` |
| `PlayTests.testPlayLevel1ToTheEnd` | taps the stored solution `001111` until `screen.win` | `l1_*.png` |
| `JourneyTests.testHomeLevelWinBack` | Home, 5 tabs, Play, level 1 won, Next, level 2, pause, Leave, Home | `journey_*.png` |
| `SmokeTests` | plain `-preview` start | `smoke_launch.png` |

Lanes are tapped by `lane.N` when present, else by position (bottom 45 pt of the scene above the booster row inside `board`).

Layout check (every screenshot): every element with an id must be fully inside the window (except inside scroll views),
and `button.* tab.* lane.* pad.* booster.* toggle.* link.*` must not reach into the bottom 21 pt home-bar strip on Face ID phones.
Problems are written next to the PNG as `<name>_layout.txt` in `ci-output`.

## Rounds
- R0 (2026-12-22): tests written, waiting for the screens/play work on main. No app screens to review yet.

## Issues
`Q-### | prio | screen | what is wrong | owner | status`

| Q | Prio | Screen | What is wrong | Owner | Status |
|---|---|---|---|---|---|
