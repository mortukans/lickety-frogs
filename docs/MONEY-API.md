# Money API (owner: money agent)

Everything about coins in/out, ads, purchases, the paywall, consent, Daily Picture and Candy Rain goes through
`MoneyFlow` (`app/App/Money/Flow/MoneyFlow.swift`). Screens and play never call `AdDirector`, `Economy.recordJourneyWin`,
`Store.buy` or `ConsentManager` directly. Pure logic lives in `app/App/Money/Logic/` and `app/App/Modes/` and is unit tested.

## Setup (screens, in GameApp / root view)

```swift
@StateObject private var services = GameServices(mode: ..., gameSounds: SoundName.lickety)
@StateObject private var money: MoneyFlow        // MoneyFlow(services: services, levels: levels, pictures: pictures)
// .environmentObject(money) on the root view. Call `await services.start()` once, then `money.start()`.
// Forward scenePhase to services.scenePhaseChanged(to:) (app open ad, pass expiry).
```

Sessions: `money.journeySession(level:)`, `money.dailySession()` (nil while the puzzle is made),
`money.startRain() -> RainStart { session, run }`. Call `money.levelStarted(session)` when a board starts
(also on "Try again"): it wires `session.onMove` to the ad rules.

`MoneyFlow` is `@MainActor ObservableObject`. It re-publishes when coins, pass state or the save change.

## End of a level (the one async call)

Order: board reports win/fail → **play** shows 0.85 s confetti (win only) → **screens** calls
`await money.levelEnded(...)` → MoneyFlow pays coins, asks `AdDirector`, shows the interstitial if allowed, runs
consent + ATT once after level 3, decides the paywall → returns `ResultScreenInput` → **screens** shows the result.
The result buttons must not exist before this call returns.

```swift
enum LevelEnd {
    case journeyWon(level: Int, stars: Int, goldCandies: Int)
    case dailyWon(stars: Int, goldCandies: Int)
    case journeyLost(level: Int)      // "Give up", or fail with no rescue left (AD-07)
    case dailyLost
    case rainOver(score: Int, waves: Int)
}

struct ResultScreenInput {
    var end: LevelEnd
    var stars: Int                 // 0 for lost / rain
    var coins: Int                 // already added to the wallet (win coins incl. Hard x2/Super x3 + gold; rain coins)
    var canDoubleCoins: Bool       // show "Double coins" (rewarded) – true for wins and rain with coins > 0
    var gift: GiftInput?           // every 10th level (first win) or Daily day 7: show the gift popup after "Next"
    var dailyStreak: Int?          // daily only, after this win
    var rainBest: Int?             // rain only
    var isNewBest: Bool            // rain only
    var sawAd: Bool                // an interstitial was really shown
    var opensPaywall: Bool         // MoneyFlow also sets `paywallRequest`; info only
}

struct GiftInput { var coins: Int; var boosters: [FrogBooster: Int]; var source: GiftSource /* .level(n) / .dailyWeek */ }
```

Gift coins and boosters are paid inside `levelEnded` (safe if the app dies). The popup only shows them.

## Rewarded buttons (all return `RewardResult`)

```swift
enum RewardResult { case earned, closedEarly, notAvailable
    var messageKey: String? }      // nil for earned, "ad.early" / "ad.none" (strings to add, see REQUESTS)
await money.doubleCoins(result)    // once per result screen, pays `result.coins` again
await money.doubleGift(gift)       // pays gift.coins again (placement levelGiftDouble)
await money.freeCoins()            // shop, +60 (game.freeCoinsPerAd)
await money.boosterWithAd(.pad)    // booster offer card, +1 piece
await money.tryHatWithAd()         // hats screen: caller sets the try-on hat if .earned
```
Always show the reward on the button. Never call these from a button that does not name the reward.

## Rescue (fail with "pond is full")

```swift
money.rescueOffer(session: PlaySession, padCount: Int? = nil) -> RescueOffer?   // nil → no offer: call levelEnded(.journeyLost/...)
struct RescueOffer { var canWatchAd: Bool; var coinPrice: Int? /* 250, nil in Candy Rain */; var isRainKeepGoing: Bool }
await money.rescueWithAd(session:) -> RewardResult        // .earned → session.revive() already called
money.rescueWithCoins(session:) -> Bool                    // false = not enough coins (toast common.nocoins)
```
Journey/daily: at most 2 rescues (`game.rescuesPerLevel`), coins or ad. Candy Rain: 1 "Keep going", ad only
(`ads.endlessContinuesPerRun`). Taking a rescue never shows an interstitial (AD-08).

## Coins, boosters, hints, pass gift

```swift
money.coins: Int
money.price(of: FrogBooster) -> Int            // from remote config game.boosterPrices
money.buyBooster(_ b: FrogBooster) -> Bool     // spends coins, +1 piece
money.buyBoosterBox() -> Bool                  // 900 coins, +2 of each
money.useHint(level: Int) -> HintSource?       // pass free hint → inventory → nil (then offer ad or coins)
money.useBooster(_ b: FrogBooster, level: Int) -> Bool   // call only when the booster did something
money.boosterOpensAt(_ b: FrogBooster) -> Int  // 4, 7, 12, 16
money.grantUnlockPiecesIfDue(level: Int) -> FrogBooster? // call when starting a level; returns the booster to show the "new booster" card for
money.claimPassGiftIfDue() -> PassGift?        // called by start() and when a pass starts; also fine on Home appear
money.pendingPassGift: PassGift?               // non-nil → show gift.daily popup (100 coins, 3 hints), then money.passGiftShown()
money.giftProgress -> (nextGiftLevel: Int, done: Int, every: Int)   // home "Gift at level {n}" bar
```

## Banner (play screen)

```swift
money.reservedBannerHeight(width:) -> CGFloat   // read once when the play screen opens; 0 with pass / remove ads
money.showsBanner(level: Int?) -> Bool          // journey level, or nil for daily/rain (progress is used)
money.bannerView(level: Int?, width:, height:) -> AnyView   // always `height` tall, banner only from level 6
```
Space is reserved from level 1 (AD-09: nothing moves at level 6).

## Purchases + paywall

```swift
@Published money.paywallRequest: PaywallSource?   // .shop, .home, .removeAds, .afterAds — present PaywallScreen when non-nil
money.openPaywall(from: PaywallSource)
money.paywallClosed()
money.displayPrice(_ kind: ProductKind) -> String // from StoreKit, fallback "€x.xx"
money.isTrialAvailable: Bool                      // false → yearly button must not say "free" (IAP-04)
await money.buy(_ kind: ProductKind) -> PurchaseOutcome   // .cancelled: just stay on the screen (IAP-08)
await money.restore() -> Bool
money.isPass / money.hasRemoveAds / money.isAdFree
money.termsURL / money.privacyURL
```
The paywall opens by itself exactly once, after the 3rd full-screen ad (`game.paywallAfterAds`), never for ad-free players.

## Daily Picture — `money.daily: DailyPictureModel`

```swift
daily.day: Int                    // PictureGenerator.dayNumber() (not the AppShell seed)
daily.level: GeneratedLevel?      // nil while it is being made (Task.detached); call daily.prepare() on Home appear
daily.isDoneToday: Bool
daily.streak: Int                 // broken when neither today nor yesterday was solved
daily.weekSlots: [DailySlot]      // 7 entries: .done / .open / .gift (index 6)
daily.secondsUntilNext: Int       // "Next picture in {t}"
money.dailySession() -> PlaySession?   // mode .daily, level 0; board plays daily.level!.definition
```

## Candy Rain — `money.startRain() -> RainStart`

```swift
let start = money.startRain()         // seed = now % 99991, wave 0 on a 12 x 20 board, 5 pads
let run = start.run                   // CandyRainModel (ObservableObject: score, wave)
start.session                         // PlaySession(mode: .endless, seed: run.seed)
run.definition, run.startState        // start the board with these
run.candyEaten(at: seconds) -> Int    // call on every eaten candy (time in seconds, monotonic); returns points added
run.score, run.wave, run.waveCount    // HUD ("Wave {n}" = run.waveCount)
run.needsWave(state:) -> Bool         // fewer than 5 rows left (eaten >= total - width*5)
run.addWave(state:) -> (LevelDefinition, BoardState)   // PictureGenerator.wave + append; play swaps them in
run.coins                             // min(300, score / 60)
```
Score: 10 per candy, plus 5 for every 8 in a row (at most +40); a row breaks after 0.9 s without a candy.
When the run is over call `await money.levelEnded(.rainOver(score: run.score, waves: run.waveCount))`.

## Rules source

All numbers: `remote_config.json` → `RemoteConfigValues.game` (`FrogRules`), `.ads`, `.economy`. No constants in views.
