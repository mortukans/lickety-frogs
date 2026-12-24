import Combine
import StoreKit
import SwiftUI

/// Where the paywall was opened from. `.afterAds` is the one time it opens by itself.
enum PaywallSource: String, Identifiable {
    case shop
    case home
    case removeAds = "remove_ads"
    case afterAds = "after_ads"
    case hats
    case settings

    var id: String { return rawValue }
}

/// What the result screen needs. Coins and gifts are already paid when this exists.
struct ResultScreenInput: Identifiable, Equatable {
    let id = UUID()
    var end: LevelEnd
    var stars = 0
    /// Already added to the wallet.
    var coins = 0
    var canDoubleCoins = false
    /// Show the gift popup after "Next". Coins and boosters are already in the save.
    var gift: GiftInput?
    var dailyStreak: Int?
    var rainBest: Int?
    var isNewBest = false
    var sawAd = false
    var opensPaywall = false

    init(end: LevelEnd) {
        self.end = end
    }

    static func == (lhs: ResultScreenInput, rhs: ResultScreenInput) -> Bool {
        return lhs.id == rhs.id
    }
}

/// The pass holder's daily gift, for the "Your pass gift for today" popup.
struct PassGift: Equatable {
    var coins: Int
    var freeHints: Int
}

/// A Candy Rain run ready to play.
struct RainStart {
    let session: PlaySession
    let run: CandyRainModel
}

extension RewardResult {
    init(_ outcome: RewardedOutcome) {
        switch outcome {
        case .earned: self = .earned
        case .closedEarly: self = .closedEarly
        case .notAvailable: self = .notAvailable
        }
    }
}

/// The one door for coins, ads, purchases, the paywall and consent. See docs/MONEY-API.md.
@MainActor
final class MoneyFlow: ObservableObject {
    /// Present the paywall while this is set; call `paywallClosed()` when it goes away.
    @Published var paywallRequest: PaywallSource? = nil
    /// A pass gift that is paid and waits for its popup. Call `passGiftShown()` after showing it.
    @Published private(set) var pendingPassGift: PassGift? = nil

    let services: GameServices
    let daily: DailyPictureModel

    private let pictures: [Picture]
    private let levelsByID: [Int: FrogLevel]
    private var ledger: MoneyLedger
    private var doubledResults: Set<UUID> = []
    private var watchers: Set<AnyCancellable> = []

    init(services: GameServices, levels: [FrogLevel], pictures: [Picture]) {
        self.services = services
        self.pictures = pictures
        var byID: [Int: FrogLevel] = [:]
        for level in levels { byID[level.id] = level }
        levelsByID = byID
        daily = DailyPictureModel(pictures: pictures, economy: services.economy)
        ledger = services.save.value(MoneyLedger.self, key: MoneyLedger.saveKey) ?? MoneyLedger()

        services.save.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &watchers)
        services.store.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &watchers)
        // IAP-02: the pass gift arrives at once when a pass (or trial) starts.
        services.store.$isPass
            .removeDuplicates()
            .dropFirst()
            .filter { $0 }
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.claimPassGiftIfDue() }
            }
            .store(in: &watchers)
    }

    /// Call once after `services.start()`.
    func start() {
        daily.prepare()
        claimPassGiftIfDue()
    }

    // MARK: Rules

    private var game: FrogRules { return services.config.values.game }
    private var adRules: AdRules { return services.config.values.ads }
    private var economy: Economy { return services.economy }

    var coins: Int { return economy.coins }
    var isPass: Bool { return services.store.isPass }
    var hasRemoveAds: Bool { return services.store.hasRemoveAds }
    var isAdFree: Bool { return services.store.isAdFree }
    var termsURL: URL? { return services.appConfig.termsURL }
    var privacyURL: URL? { return services.appConfig.privacyURL }

    private func saveLedger() {
        services.save.setValue(ledger, key: MoneyLedger.saveKey)
    }

    // MARK: Sessions

    func journeySession(level: Int) -> PlaySession {
        return PlaySession(mode: .journey, level: level, seed: UInt32(max(0, level)))
    }

    /// nil while today's puzzle is still being made.
    func dailySession() -> PlaySession? {
        daily.prepare()
        guard daily.level != nil else { return nil }
        return PlaySession(mode: .daily, level: 0, seed: UInt32(truncatingIfNeeded: daily.day))
    }

    func startRain() -> RainStart {
        let seed = CandyRainModel.newSeed()
        let run = CandyRainModel(pictures: pictures, seed: seed, rules: game)
        return RainStart(session: PlaySession(mode: .endless, level: 0, seed: UInt32(seed)), run: run)
    }

    /// Call when a level, daily or run starts (also after "Try again"). Wires move reports to the ad rules.
    func levelStarted(_ session: PlaySession) {
        let director = services.director
        session.onMove = { [weak director] in director?.notePlay() }
        director.notePlay()
    }

    // MARK: End of a level

    /// The end of a level: pays coins and gifts, shows an interstitial if allowed (AdPacer), asks consent and
    /// tracking once after level 3, and decides the paywall. Show the result buttons only after this returns.
    func levelEnded(_ end: LevelEnd, playedDay: Int? = nil, willShowAd: (() async -> Void)? = nil) async -> ResultScreenInput {
        return await showEnd(payEnd(end, playedDay: playedDay), willShowAd: willShowAd)
    }

    /// Part 1: pays coins and gifts, raises the progress and writes the save. Call it the moment the level is over,
    /// before any animation, so that nothing is lost when the app is closed (R01 B-045).
    func payEnd(_ end: LevelEnd, playedDay: Int? = nil) -> ResultScreenInput {
        var input = ResultScreenInput(end: end)

        switch end {
        case .journeyWon(let level, let stars, let gold):
            let oldStars = services.save.data.stars[level]
            let payout = FrogPayout.journeyWin(
                stars: stars, oldStars: oldStars, tag: levelsByID[level]?.hard, goldCandies: gold,
                economy: services.config.values.economy, game: game)
            services.save.update { data in
                data.stars[level] = max(stars, data.stars[level] ?? 0)
                data.highestLevelFinished = max(level, data.highestLevelFinished)
            }
            economy.addCoins(payout.total, source: "level_win")
            input.stars = stars
            input.coins = payout.total
            if oldStars == nil, GiftSchedule.isGiftLevel(level, every: game.giftEveryLevels) {
                input.gift = payGift(.level(level))
            }

        case .dailyWon(let stars, let gold):
            input.stars = stars
            let result = daily.recordWin(playedDay: playedDay)
            input.dailyStreak = result.streak
            if result.isNew {
                let payout = FrogPayout.dailyWin(goldCandies: gold, game: game)
                economy.addCoins(payout.total, source: "daily")
                input.coins = payout.total
                if DailyWeek.isGiftDay(streak: result.streak) {
                    input.gift = payGift(.dailyWeek(streak: result.streak))
                }
                services.notifications.reschedule()
            }

        case .journeyLost, .dailyLost:
            break

        case .rainOver(let score, let waves):
            let oldBest = services.save.data.bestScores[CandyRainModel.modeKey] ?? 0
            input.isNewBest = economy.recordEndlessRun(mode: CandyRainModel.modeKey, score: score)
            input.rainBest = max(oldBest, score)
            let coins = FrogPayout.rainCoins(score: score, game: game)
            economy.addCoins(coins, source: "candy_rain")
            input.coins = coins
            services.analytics.log(.custom(name: "rain_end", params: ["score": String(score), "waves": String(waves)]))
        }
        input.canDoubleCoins = end.isWin && input.coins > 0 && adRules.rewardedEnabled
        services.save.flush()
        return input
    }

    /// Part 2, after the confetti: the ad if AdPacer allows one, then consent.
    func showEnd(_ paid: ResultScreenInput, willShowAd: (() async -> Void)? = nil) async -> ResultScreenInput {
        var input = paid
        let end = paid.end
        let sawAd = await services.director.levelEnded(end.adTrigger, level: end.adLevel, willShow: willShowAd)
        input.sawAd = sawAd
        if sawAd {
            // R01-08: not between the ad and the result. The play screen opens it after "Next".
            input.opensPaywall = noteFullScreenAd()
        }
        // The consent questions come when the player leaves the result (LFPlayView.leaveResult), R02-01.
        return input
    }

    private func noteFullScreenAd() -> Bool {
        let opens = ledger.noteFullScreenAd(isAdFree: isAdFree, threshold: game.paywallAfterAds)
        saveLedger()
        return opens
    }

    private func payGift(_ source: GiftSource) -> GiftInput {
        ledger.giftsGiven += 1
        let boosters = GiftSchedule.boosters(forGift: ledger.giftsGiven)
        saveLedger()
        economy.addCoins(game.giftCoins, source: "gift")
        for (booster, count) in boosters {
            economy.addBooster(booster.rawValue, count: count)
        }
        return GiftInput(coins: game.giftCoins, boosters: boosters, source: source)
    }

    // MARK: Rewarded

    private func watch(_ placement: RewardedPlacement) async -> RewardResult {
        services.analytics.log(.rewardedOffered(placement: placement.rawValue))
        return RewardResult(await services.watchRewarded(placement))
    }

    /// "Double coins" on the result screen. Once per result.
    func doubleCoins(_ input: ResultScreenInput) async -> RewardResult {
        guard input.canDoubleCoins, !doubledResults.contains(input.id) else { return .notAvailable }
        let result = await watch(.doubleCoins)
        if result == .earned {
            doubledResults.insert(input.id)
            economy.addCoins(input.coins, source: "double_coins")
        }
        return result
    }

    /// "Double it" on the gift popup.
    func doubleGift(_ gift: GiftInput) async -> RewardResult {
        let result = await watch(.levelGiftDouble)
        if result == .earned {
            economy.addCoins(gift.coins, source: "gift_double")
        }
        return result
    }

    /// Shop: "Free coins" (+60).
    func freeCoins() async -> RewardResult {
        let result = await watch(.freeCoins)
        if result == .earned {
            economy.addCoins(game.freeCoinsPerAd, source: "free_coins")
        }
        return result
    }

    var freeCoinsAmount: Int { return game.freeCoinsPerAd }

    /// Booster offer card: one free piece for an ad.
    func boosterWithAd(_ booster: FrogBooster) async -> RewardResult {
        let result = await watch(booster == .hint ? .hint : .booster)
        if result == .earned {
            economy.addBooster(booster.rawValue, count: 1)
            trackBought(booster, way: "ad")
        }
        return result
    }

    /// Hats: "Try once". The caller puts the hat on for one level when this is `.earned`.
    func tryHatWithAd() async -> RewardResult {
        return await watch(.skinTryOut)
    }

    // MARK: Rescue

    func rescueOffer(session: PlaySession, padCount: Int? = nil) -> RescueOffer? {
        return RescueRules.offer(isRain: session.mode == .endless, revivesUsed: session.revives, padCount: padCount,
                                 game: game, ads: adRules)
    }

    /// The free rescue (or Candy Rain "Keep going"). On `.earned` the session is revived already.
    func rescueWithAd(session: PlaySession, padCount: Int? = nil) async -> RewardResult {
        guard rescueOffer(session: session, padCount: padCount)?.canWatchAd == true else { return .notAvailable }
        let result = await watch(session.mode == .endless ? .endlessContinue : .revive)
        if result == .earned {
            services.analytics.log(.custom(name: "rescue_used", params: ["way": "ad", "mode": session.mode.rawValue, "level": String(session.level)]))
            session.revive()
        }
        return result
    }

    /// The 250-coin rescue. False when there are not enough coins (show common.nocoins).
    func rescueWithCoins(session: PlaySession, padCount: Int? = nil) -> Bool {
        // Only while the level is really lost, so a second tap cannot pay twice (R01 B-046).
        guard case .some(.failed) = session.report else { return false }
        guard let price = rescueOffer(session: session, padCount: padCount)?.coinPrice,
              economy.spendCoins(price, item: "rescue") else { return false }
        services.analytics.log(.custom(name: "rescue_used", params: ["way": "coins", "mode": session.mode.rawValue, "level": String(session.level)]))
        session.revive()
        return true
    }

    // MARK: Boosters and hints

    func price(of booster: FrogBooster) -> Int {
        return game.boosterPrices[booster.rawValue] ?? booster.price
    }

    func count(of booster: FrogBooster) -> Int {
        return economy.count(of: booster.rawValue)
    }

    func boosterOpensAt(_ booster: FrogBooster) -> Int {
        return game.boosterOpensAtLevel[booster.rawValue] ?? booster.opensAtLevel
    }

    var boosterBoxPrice: Int { return game.boosterBoxPrice }

    /// Buys one piece with coins. False when there are not enough coins.
    func buyBooster(_ booster: FrogBooster) -> Bool {
        guard economy.spendCoins(price(of: booster), item: "booster_\(booster.rawValue)") else { return false }
        economy.addBooster(booster.rawValue, count: 1)
        trackBought(booster, way: "coins")
        return true
    }

    private func trackBought(_ booster: FrogBooster, way: String) {
        services.analytics.log(.custom(name: "booster_bought", params: ["kind": booster.rawValue, "way": way]))
    }

    /// The booster box: 2 of each, 900 coins.
    func buyBoosterBox() -> Bool {
        guard economy.spendCoins(game.boosterBoxPrice, item: "booster_box") else { return false }
        for booster in FrogBooster.allCases {
            economy.addBooster(booster.rawValue, count: 2)
            trackBought(booster, way: "box")
        }
        return true
    }

    /// Free hints of the pass first, then the inventory. Nil: show the booster offer card (ad or coins).
    func useHint(level: Int) -> HintSource? {
        let hasFree = economy.freeHintsLeft(isPass: isPass) > 0
        guard hasFree || economy.count(of: Economy.hintKey) > 0 else { return nil }
        return economy.useHint(level: level, isPass: isPass)
    }

    /// Hint pieces the player can use now, pass hints included (for the booster badge).
    var hintsAvailable: Int {
        return economy.count(of: Economy.hintKey) + economy.freeHintsLeft(isPass: isPass)
    }

    /// Takes one piece. Call only when the booster really did something. Hints go through `useHint`.
    func useBooster(_ booster: FrogBooster, level: Int) -> Bool {
        if booster == .hint { return useHint(level: level) != nil }
        return economy.useBooster(booster.rawValue, level: level)
    }

    /// Call when a journey level starts. Returns the booster whose "new booster" card to show (2 free pieces given).
    func grantUnlockPiecesIfDue(level: Int) -> FrogBooster? {
        for booster in FrogBooster.allCases where boosterOpensAt(booster) == level {
            guard !ledger.unlockedBoosters.contains(booster.rawValue) else { continue }
            ledger.unlockedBoosters.append(booster.rawValue)
            saveLedger()
            economy.addBooster(booster.rawValue, count: game.boosterStartPieces)
            return booster
        }
        return nil
    }

    // MARK: Gifts

    /// For the home bar "Gift at level {n}".
    var giftProgress: (nextGiftLevel: Int, done: Int, every: Int) {
        let next = services.save.data.highestLevelFinished + 1
        let every = game.giftEveryLevels
        return (GiftSchedule.nextGiftLevel(nextLevel: next, every: every),
                GiftSchedule.doneInGroup(nextLevel: next, every: every), every)
    }

    /// Pays the pass gift (100 coins; 3 free hints run by themselves) once a day. Call on Home appear.
    @discardableResult
    func claimPassGiftIfDue() -> PassGift? {
        let coins = economy.claimPassGift(isPass: isPass)
        guard coins > 0 else { return nil }
        let gift = PassGift(coins: coins, freeHints: economy.freeHintsLeft(isPass: isPass))
        pendingPassGift = gift
        return gift
    }

    func passGiftShown() {
        pendingPassGift = nil
    }

    // MARK: Banner

    /// Read once when the play screen opens and keep it for that level. 0 with the pass or Remove ads.
    func reservedBannerHeight(width: CGFloat) -> CGFloat {
        return services.director.reservedBannerHeight(width: width)
    }

    /// Journey level, or nil for Daily and Candy Rain (overall progress is used).
    func showsBanner(level: Int?) -> Bool {
        return services.director.showsBanner(currentLevel: level)
    }

    /// The banner strip. Always the reserved height, empty below level 6 (AD-09).
    func bannerView(level: Int?, width: CGFloat, height: CGFloat) -> AnyView {
        return AnyView(BannerSlot(level: level, width: width, height: height).environmentObject(services.director))
    }

    // MARK: Paywall and purchases

    func openPaywall(from source: PaywallSource) {
        guard paywallRequest == nil else { return }
        services.analytics.log(.paywallShown(from: source.rawValue))
        paywallRequest = source
    }

    func paywallClosed() {
        paywallRequest = nil
    }

    var isTrialAvailable: Bool { return services.store.isTrialAvailable }
    var productsLoaded: Bool { return !services.store.products.isEmpty }

    /// The store's price in the player's currency. Nil until StoreKit answers: show "–" and keep the button off.
    func displayPrice(_ kind: ProductKind) -> String? {
        if let product = services.store.products[kind] { return product.displayPrice }
        // Design screenshots only.
        guard LFLaunch.current.isPreview, !LFLaunch.current.isOffline else { return nil }
        switch kind {
        case .passYearly: return "€19.99"
        case .passMonthly: return "€3.99"
        case .removeAds: return "€7.99"
        case .coinsSmall: return "€1.99"
        case .coinsMedium: return "€4.99"
        case .coinsLarge: return "€9.99"
        }
    }

    /// Coins in a pack, from remote config.
    func coinAmount(_ kind: ProductKind) -> Int {
        let rules = services.config.values.economy
        switch kind {
        case .coinsSmall: return rules.coinPackSmall
        case .coinsMedium: return rules.coinPackMedium
        case .coinsLarge: return rules.coinPackLarge
        case .passMonthly, .passYearly, .removeAds: return 0
        }
    }

    /// `.cancelled`: stay on the screen, no error window (IAP-08). Coins are paid by the kit, exactly once.
    func buy(_ kind: ProductKind) async -> PurchaseOutcome {
        if services.store.products.isEmpty { await services.store.loadProducts() }
        let startsTrial = kind == .passYearly && isTrialAvailable
        let outcome = await services.store.buy(kind)
        if outcome == .success, startsTrial { services.analytics.log(.custom(name: "trial_start", params: [:])) }
        if outcome == .success, !kind.isCoinPack, services.store.isAdFree, paywallRequest != nil {
            paywallRequest = nil
        }
        return outcome
    }

    func restore() async -> Store.RestoreOutcome {
        return await services.store.restore()
    }
}
