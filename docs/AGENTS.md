# How the agents work on Lickety Frogs

Repo: `D:\VM Linux 2\PROJECTS\lickety-frogs` → GitHub `mortukans/lickety-frogs` (public). Branch `main` is the truth.
Hand-off package (read-only reference, gitignored): `handoff/` — start with `handoff/01_PROMPTS/01-DEVELOPER-AGENT.md`,
`handoff/02_DESIGN/*`, `handoff/03_PLAYABLE_PROTOTYPE/src/*.js` (engine.js is the law), `handoff/06_SCREENS/*.png`.

App: XcodeGen project in `app/` (`app/project.yml`), made by `handoff/08_IOS_STARTER/make-app.sh`.
Bundle id `lv.licketyfrogs.app`, App Store Connect app id 6850789859 ("Lickety Frogs: Color Puzzle"), team QTWDCAAT9P.
iOS 17+, iPhone portrait, Swift 5 mode, SwiftUI shell + SpriteKit play field, only Google Mobile Ads + UMP as packages.

## There is no Mac here
Nothing compiles on this Windows PC. The only compiler is GitHub Actions:
- `.github/workflows/ios-ci.yml` runs on **every push to any branch**: xcodegen → build + unit tests on a simulator → Release build
  → (if `app/UITests` exists) UI screenshots on iPhone SE, 17 Pro, 17 Pro Max. Log + screenshots in the `ci-output` artifact.
- Watch a run: `gh run list -R mortukans/lickety-frogs -b <branch> -L 3`, then `gh run watch <id> -R mortukans/lickety-frogs --exit-status`
  (blocking is fine for you) and `gh run view <id> -R mortukans/lickety-frogs --log-failed | tail -200`.
  Screenshots: `gh run download <id> -R mortukans/lickety-frogs -n ci-output -D <scratch dir>`, then look at the PNGs.
- Each run takes ~10–20 min. Batch your fixes: read the whole error list, fix everything you can, push once.
- `.github/workflows/testflight.yml` (manual) ships to TestFlight. **Only the coordinator runs it.**

## Branches and merging
- Work on your own branch `agent/<name>` in your own worktree. Push it to get CI.
- When your branch CI is green: `git fetch && git rebase origin/main`, push again, wait for green, then
  `git push origin HEAD:main` (fast-forward only — never force-push main). If main moved meanwhile, rebase again.
- Rebase on `origin/main` at least every hour so you build on everyone's fixes.
- Never commit secrets, `handoff/`, build products or `.xcodeproj` (generated).
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Who owns which files (edit only yours; ask the coordinator for anything else)
| Agent | Owns |
|---|---|
| core | `app/App/FrogEngine.swift`, `FrogLevel.swift`, `FrogRules.swift`, `PictureGenerator.swift`, `app/GameTests/`, `app/GameKitLite/**` (compile fixes only, keep logic), `app/project.yml`, `.github/`, `tools/check-vectors.mjs` |
| play | `app/App/FrogScene.swift`, `FrogBoard.swift`, `FrogTiming.swift`, new files in `app/App/Play/` (scene, nodes, effects, sound/haptic calls, boosters, rescue, twists) |
| screens | `app/App/GameApp.swift`, new files in `app/App/Screens/` (all SwiftUI screens, tab bar, map, gallery, hats, shop UI, settings, onboarding), `app/Resources/Localizable.xcstrings` |
| money | new files in `app/App/Modes/` (Candy Rain, Daily Picture), `app/App/Money/` (ad + purchase + consent wiring, end-of-level flow), `app/Resources/Config.plist`, `Products.storekit`, `remote_config.json` |
| qa | `app/UITests/` (UI tests + screenshot journeys), `docs/QA.md` |
| store | `docs/site/` (privacy, terms, support, app-ads.txt), `tools/asc/*` except client/setup/testers, `app/fastlane/metadata/` |

If you need a change in someone else's file (e.g. a new XcodeGen target, a hook in the scene), write it in `docs/REQUESTS.md`
(one line: `from → to | file | what | why`) and tell the coordinator in your final report. Small, obviously-needed one-line
hooks are OK if you mention them in the commit message.

## Contracts between agents
- Engine (`FrogEngine`, `BoardState`, `LevelDefinition`) is pure Foundation. Nobody changes rules, levels or vectors.
- The play field talks to the shell only through `PlaySession` (GameKitLite/Sources/App/PlaySession.swift):
  `reportMove()`, `reportWin(stars:)`, `reportFail(score:)`, `revives`, `isPaused`.
- Screens own navigation. The end of a level is: 0.85 s confetti (play) → `AdDirector.levelEnded` (money) → result screen (screens).
  money exposes one async function for that; screens calls it.
- Debug builds and the `-preview` launch argument never show real ads. Test ad IDs only until the coordinator swaps them in.
- UI tests find things by `accessibilityIdentifier`. Use ids like `screen.home`, `tab.map`, `button.play`, `lane.0`, `pad.2`.
- Texts come from `strings.en.json` keys (then the String Catalog). No hard-coded English in views.
- No emoji or SF Symbols as game art. Art is in `app/Resources/Assets.xcassets` (see `handoff/05_ART/sprites.json` for anchors).

## Report back
Your last message: what is done and verified on CI (run URL), what is not done, open issues (D-/A-/Q- numbers), and requests for others.
