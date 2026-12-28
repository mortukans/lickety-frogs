import XCTest

/// Money rules of Lickety Frogs (owner: money agent): coins, gifts, Daily Picture, Candy Rain, rescue, paywall,
/// and the end-of-level ad decisions against QA cases AD-01..AD-16 and IAP-*.
@MainActor
final class MoneyTests: XCTestCase {

    private let game = FrogRules()
    private var economyRules: EconomyRules {
        var rules = EconomyRules()
        rules.winCoins = 20
        rules.coinsPerStar = 5
        return rules
    }

    // MARK: remote_config.json

    private func bundledConfig() throws -> RemoteConfigValues {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/remote_config.json")
        let object = try XCTUnwrap(RemoteConfig.dictionary(from: Data(contentsOf: url)))
        return try XCTUnwrap(RemoteConfig.decode(object), "remote_config.json must decode, game block included")
    }

    /// Plays level after level, two minutes each, every ad loads: the decide-and-record steps of AdDirector.levelEnded.
    private func levelsWithAds(_ levels: ClosedRange<Int>, start: AdHistory = AdHistory(), rules: AdRules) -> [Int] {
        var past = start
        var now: TimeInterval = 1_000_000
        var shown: [Int] = []
        for level in levels {
            past.recordPlay()
            now += 120
            let context = AdContext(progressLevel: level, now: now)
            if AdPacer.interstitial(trigger: .levelWon, context: context, history: past, rules: rules) == .show {
                past.recordInterstitial(at: now)
                shown.append(level)
            } else {
                past.recordGameWithoutInterstitial()
            }
        }
        return shown
    }

    func testAdAfterEveryFifthLevelAndEveryThirdFromLevel50() throws {
        let rules = try bundledConfig().sanitised().ads
        XCTAssertEqual(levelsWithAds(1...64, rules: rules), [4, 9, 14, 19, 24, 29, 34, 39, 44, 49, 52, 55, 58, 61, 64])
    }

    /// Closing the app must not bring the next ad earlier: the count is in the save.
    func testAdCountSurvivesARestart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let first = SaveStore(folder: folder)
        first.update { data in
            data.adHistory.recordInterstitial(at: 1_000)
            data.adHistory.recordPlay()
            data.adHistory.recordGameWithoutInterstitial()
        }
        XCTAssertTrue(first.flush())
        let again = SaveStore(folder: folder).data.adHistory
        XCTAssertEqual(again.gamesSinceLastInterstitial, 1)
        let rules = try bundledConfig().sanitised().ads
        XCTAssertEqual(AdPacer.interstitial(trigger: .levelWon, context: AdContext(progressLevel: 20, now: 900_000),
                                            history: again, rules: rules), .skip(.tooFewGames))
        XCTAssertEqual(AdPacer.appOpen(awaySeconds: rules.appOpenAwaySeconds, dayNumber: 3,
                                       context: AdContext(progressLevel: 20, now: 900_000), history: again, rules: rules), .show)
    }

    func testRemoteConfigFileMatchesMonetization() throws {
        let values = try bundledConfig()
        XCTAssertEqual(values.game, FrogRules(), "game block equals the FrogRules defaults")
        var ads = AdRules()   // MONETIZATION §2, plus the owner's rule of 28 December: every 5 games, every 3 from level 50
        ads.gamesBetweenInterstitials = 5
        ads.denseGamesFromLevel = 50
        ads.denseGamesBetweenInterstitials = 3
        XCTAssertEqual(values.ads, ads)
        XCTAssertEqual(values.economy.startCoins, 300)
        XCTAssertEqual(values.economy.winCoins, 20)
        XCTAssertEqual(values.economy.coinsPerStar, 5)
        XCTAssertEqual(values.economy.coinPackSmall, 1_200)
        XCTAssertEqual(values.economy.coinPackMedium, 3_600)
        XCTAssertEqual(values.economy.coinPackLarge, 9_000)
        XCTAssertEqual(values.economy.passDailyCoins, 100)
        XCTAssertEqual(values.economy.passFreeHintsPerDay, 3)
        XCTAssertEqual(values.consentAfterLevel, 3)
        XCTAssertEqual(values.game.paywallAfterAds, 3)
    }

    // MARK: Coins

    func testWinCoinsNormalHardSuper() {
        let normal = FrogPayout.journeyWin(stars: 3, oldStars: nil, tag: nil, goldCandies: 0, economy: economyRules, game: game)
        XCTAssertEqual(normal.total, 35)
        let hard = FrogPayout.journeyWin(stars: 3, oldStars: nil, tag: .hard, goldCandies: 0, economy: economyRules, game: game)
        XCTAssertEqual(hard.total, 70)
        let superHard = FrogPayout.journeyWin(stars: 3, oldStars: nil, tag: .superHard, goldCandies: 0,
                                              economy: economyRules, game: game)
        XCTAssertEqual(superHard.total, 105)
        let oneStar = FrogPayout.journeyWin(stars: 1, oldStars: nil, tag: nil, goldCandies: 0, economy: economyRules, game: game)
        XCTAssertEqual(oneStar.total, 25)
    }

    func testGoldCandiesPayFiveEachAndAreNotMultiplied() {
        let payout = FrogPayout.journeyWin(stars: 3, oldStars: nil, tag: .hard, goldCandies: 3, economy: economyRules, game: game)
        XCTAssertEqual(payout.level, 70)
        XCTAssertEqual(payout.gold, 15)
        XCTAssertEqual(payout.total, 85)
    }

    func testReplayPaysOnlyNewStars() {
        let same = FrogPayout.journeyWin(stars: 3, oldStars: 3, tag: nil, goldCandies: 0, economy: economyRules, game: game)
        XCTAssertEqual(same.total, 0)
        let better = FrogPayout.journeyWin(stars: 3, oldStars: 1, tag: nil, goldCandies: 0, economy: economyRules, game: game)
        XCTAssertEqual(better.total, 10)
        let betterHard = FrogPayout.journeyWin(stars: 3, oldStars: 2, tag: .hard, goldCandies: 0, economy: economyRules, game: game)
        XCTAssertEqual(betterHard.total, 10)
        let worse = FrogPayout.journeyWin(stars: 1, oldStars: 3, tag: nil, goldCandies: 0, economy: economyRules, game: game)
        XCTAssertEqual(worse.total, 0)
    }

    func testDailyAndRainCoins() {
        XCTAssertEqual(FrogPayout.dailyWin(goldCandies: 0, game: game).total, 80)
        XCTAssertEqual(FrogPayout.dailyWin(goldCandies: 2, game: game).total, 90)
        XCTAssertEqual(FrogPayout.rainCoins(score: 59, game: game), 0)
        XCTAssertEqual(FrogPayout.rainCoins(score: 4_830, game: game), 80)
        XCTAssertEqual(FrogPayout.rainCoins(score: 18_000, game: game), 300)
        XCTAssertEqual(FrogPayout.rainCoins(score: 1_000_000, game: game), 300)
    }

    // MARK: Candy Rain score

    func testRainPointsPerRun() {
        XCTAssertEqual(CandyRainScore.points(forRun: 1, perCandy: 10), 10)
        XCTAssertEqual(CandyRainScore.points(forRun: 7, perCandy: 10), 10)
        XCTAssertEqual(CandyRainScore.points(forRun: 8, perCandy: 10), 15)
        XCTAssertEqual(CandyRainScore.points(forRun: 16, perCandy: 10), 20)
        XCTAssertEqual(CandyRainScore.points(forRun: 63, perCandy: 10), 45)
        XCTAssertEqual(CandyRainScore.points(forRun: 64, perCandy: 10), 50)
        XCTAssertEqual(CandyRainScore.points(forRun: 500, perCandy: 10), 50, "bonus is at most +40")
    }

    func testRainRunBreaksAfterPointNineSeconds() {
        var score = CandyRainScore()
        for index in 0..<8 {
            score.candyEaten(at: Double(index) * 0.1)   // last one at 0.7 s
        }
        XCTAssertEqual(score.score, 7 * 10 + 15)
        XCTAssertEqual(score.run, 8)
        score.candyEaten(at: 0.7 + 0.85)   // still in the row
        XCTAssertEqual(score.run, 9)
        score.candyEaten(at: 0.7 + 0.85 + 0.95)   // broken
        XCTAssertEqual(score.run, 1)
        XCTAssertEqual(score.score, 7 * 10 + 15 + 15 + 10)
        XCTAssertEqual(score.eaten, 10)
    }

    func testRainSeedAndFirstBoard() {
        XCTAssertEqual(CandyRainModel.newSeed(now: Date(timeIntervalSince1970: 99_991 * 3 + 17.9)), 17)
        let wave = PictureGenerator.Wave(title: "t", pictureID: "p", grid: ["rrrrrrrrrrrr", "bbbbbbbbbbbb"],
                                         lines: [[Frog(color: 0, belly: 12)], [Frog(color: 1, belly: 12)], [], []])
        let board = CandyRainModel.firstBoard(wave)
        XCTAssertEqual(board.width, 12)
        XCTAssertEqual(board.height, 20)
        XCTAssertEqual(board.total, 24)
        XCTAssertEqual(board.pads, 5)
        XCTAssertEqual(board.lines.count, 4)
        XCTAssertEqual(board.lines[0].first?.belly, 12)
    }

    // MARK: Daily Picture

    func testDailyDayNumber() {
        let utc = TimeZone(identifier: "UTC")!
        let riga = TimeZone(identifier: "Europe/Riga")!
        var parts = DateComponents()
        parts.year = 2026; parts.month = 12; parts.day = 22; parts.hour = 12
        parts.timeZone = utc
        let noon = Calendar(identifier: .gregorian).date(from: parts)!
        XCTAssertEqual(PictureGenerator.dayNumber(for: noon, timeZone: utc), 20_809)
        XCTAssertEqual(PictureGenerator.dayNumber(for: Date(timeIntervalSince1970: 0), timeZone: utc), 0)
        // 23:30 UTC is already the next day in Riga (UTC+2 in winter).
        let late = noon.addingTimeInterval(11.5 * 3_600)
        XCTAssertEqual(PictureGenerator.dayNumber(for: late, timeZone: utc), 20_809)
        XCTAssertEqual(PictureGenerator.dayNumber(for: late, timeZone: riga), 20_810)
    }

    func testDailyWeekSlotsAndGiftDay() {
        XCTAssertEqual(DailyWeek.slots(streak: 0, doneToday: false).filter { $0.isDone }.count, 0)
        XCTAssertEqual(DailyWeek.slots(streak: 3, doneToday: true).filter { $0.isDone }.count, 3)
        XCTAssertEqual(DailyWeek.slots(streak: 7, doneToday: true).filter { $0.isDone }.count, 7, "day 7 done: full row")
        XCTAssertEqual(DailyWeek.slots(streak: 7, doneToday: false).filter { $0.isDone }.count, 0)
        XCTAssertEqual(DailyWeek.slots(streak: 9, doneToday: true).filter { $0.isDone }.count, 2)
        XCTAssertTrue(DailyWeek.slots(streak: 1, doneToday: true)[6].isGift)
        XCTAssertFalse(DailyWeek.isGiftDay(streak: 0))
        XCTAssertFalse(DailyWeek.isGiftDay(streak: 6))
        XCTAssertTrue(DailyWeek.isGiftDay(streak: 7))
        XCTAssertTrue(DailyWeek.isGiftDay(streak: 14))
    }

    func testDailyModelStreakAndSingleWin() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let save = SaveStore(folder: folder)
        let economy = Economy(save: save, config: RemoteConfig(hostedURL: nil), analytics: ConsoleAnalytics())
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let model = DailyPictureModel(pictures: [], economy: economy, now: { clock })
        XCTAssertFalse(model.isDoneToday)
        XCTAssertEqual(model.recordWin().streak, 1)
        XCTAssertFalse(model.recordWin().isNew, "the same day pays once")
        for day in 2...7 {
            clock = clock.addingTimeInterval(86_400)
            let result = model.recordWin()
            XCTAssertTrue(result.isNew)
            XCTAssertEqual(result.streak, day)
        }
        XCTAssertTrue(DailyWeek.isGiftDay(streak: model.streak))
        clock = clock.addingTimeInterval(3 * 86_400)
        XCTAssertEqual(model.streak, 0, "missed days break the streak")
        XCTAssertEqual(model.recordWin().streak, 1)
        XCTAssertGreaterThan(model.secondsUntilNext, 0)
        XCTAssertLessThanOrEqual(model.secondsUntilNext, 86_400)
    }

    // MARK: Gifts

    func testGiftEveryTenLevels() {
        XCTAssertTrue(GiftSchedule.isGiftLevel(10, every: 10))
        XCTAssertTrue(GiftSchedule.isGiftLevel(300, every: 10))
        XCTAssertFalse(GiftSchedule.isGiftLevel(9, every: 10))
        XCTAssertFalse(GiftSchedule.isGiftLevel(11, every: 10))
        XCTAssertEqual(GiftSchedule.nextGiftLevel(nextLevel: 1, every: 10), 10)
        XCTAssertEqual(GiftSchedule.nextGiftLevel(nextLevel: 10, every: 10), 10)
        XCTAssertEqual(GiftSchedule.nextGiftLevel(nextLevel: 11, every: 10), 20)
        XCTAssertEqual(GiftSchedule.doneInGroup(nextLevel: 1, every: 10), 0)
        XCTAssertEqual(GiftSchedule.doneInGroup(nextLevel: 10, every: 10), 9)
        XCTAssertEqual(GiftSchedule.boosters(forGift: 1), [.pad: 1, .hint: 1])
        XCTAssertEqual(GiftSchedule.boosters(forGift: 2), [.lick: 1, .shuffle: 1])
        XCTAssertEqual(GiftSchedule.boosters(forGift: 3), [.pad: 1, .hint: 1])
    }

    // MARK: Rescue

    func testRescueLimits() {
        let ads = AdRules()
        let first = RescueRules.offer(isRain: false, revivesUsed: 0, padCount: 5, game: game, ads: ads)
        XCTAssertEqual(first, RescueOffer(canWatchAd: true, coinPrice: 250, isRainKeepGoing: false))
        XCTAssertNotNil(RescueRules.offer(isRain: false, revivesUsed: 1, padCount: 6, game: game, ads: ads))
        XCTAssertNil(RescueRules.offer(isRain: false, revivesUsed: 2, padCount: 6, game: game, ads: ads), "at most 2")
        XCTAssertNil(RescueRules.offer(isRain: false, revivesUsed: 0, padCount: 7, game: game, ads: ads), "pond is full")
        let rain = RescueRules.offer(isRain: true, revivesUsed: 0, padCount: nil, game: game, ads: ads)
        XCTAssertEqual(rain, RescueOffer(canWatchAd: true, coinPrice: nil, isRainKeepGoing: true))
        XCTAssertNil(RescueRules.offer(isRain: true, revivesUsed: 1, padCount: nil, game: game, ads: ads), "1 per run")
        var off = AdRules()
        off.rewardedEnabled = false
        XCTAssertEqual(RescueRules.offer(isRain: false, revivesUsed: 0, padCount: nil, game: game, ads: off)?.canWatchAd, false)
        XCTAssertNil(RescueRules.offer(isRain: true, revivesUsed: 0, padCount: nil, game: game, ads: off))
    }

    // MARK: Paywall by itself

    func testPaywallOpensOnceAfterThirdFullScreenAd() throws {
        var ledger = MoneyLedger()
        XCTAssertFalse(ledger.noteFullScreenAd(isAdFree: false, threshold: 3))
        XCTAssertFalse(ledger.noteFullScreenAd(isAdFree: false, threshold: 3))
        XCTAssertTrue(ledger.noteFullScreenAd(isAdFree: false, threshold: 3))
        XCTAssertFalse(ledger.noteFullScreenAd(isAdFree: false, threshold: 3))
        XCTAssertEqual(ledger.fullScreenAdsSeen, 4)

        var paying = MoneyLedger()
        for _ in 0..<5 { XCTAssertFalse(paying.noteFullScreenAd(isAdFree: true, threshold: 3)) }

        let old = try JSONDecoder().decode(MoneyLedger.self, from: Data("{\"giftsGiven\": 4}".utf8))
        XCTAssertEqual(old.giftsGiven, 4)
        XCTAssertFalse(old.paywallAutoShown)
        let again = try JSONDecoder().decode(MoneyLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(again, ledger)
    }

    // MARK: Level end → ad trigger

    func testLevelEndTriggers() {
        XCTAssertEqual(LevelEnd.journeyWon(level: 4, stars: 3, goldCandies: 0).adTrigger, .levelWon)
        XCTAssertEqual(LevelEnd.journeyWon(level: 4, stars: 3, goldCandies: 0).adLevel, 4)
        XCTAssertEqual(LevelEnd.dailyWon(stars: 3, goldCandies: 0).adTrigger, .levelWon)
        XCTAssertNil(LevelEnd.dailyWon(stars: 3, goldCandies: 0).adLevel)
        XCTAssertEqual(LevelEnd.journeyLost(level: 9).adTrigger, .levelFailed)
        XCTAssertEqual(LevelEnd.dailyLost.adTrigger, .levelFailed)
        XCTAssertEqual(LevelEnd.rainOver(score: 10, waves: 1).adTrigger, .endlessGameOver)
        XCTAssertNil(LevelEnd.rainOver(score: 10, waves: 1).adLevel)
    }

    func testRewardTexts() {
        XCTAssertNil(RewardResult.earned.messageKey)
        XCTAssertEqual(RewardResult.closedEarly.messageKey, "ad.early")   // AD-12
        XCTAssertEqual(RewardResult.notAvailable.messageKey, "ad.none")   // AD-13
    }

    // MARK: QA cases AD-01..AD-16 (AdPacer + LevelEnd, recorded the way AdDirector records)

    /// A player's ad timeline: the same bookkeeping AdDirector does around AdPacer.
    private struct Timeline {
        var rules = AdRules()
        var history = AdHistory()
        var highestFinished = 0
        var rainRuns = 0
        var isPass = false
        var hasRemoveAds = false
        var shown = 0

        func progress(_ level: Int?) -> Int {
            var value = max(level ?? 0, highestFinished)
            if rules.endlessRunsCountAsLevels { value = max(value, rainRuns) }
            return value
        }

        func context(_ level: Int?, at time: TimeInterval) -> AdContext {
            return AdContext(progressLevel: progress(level), now: time, isPass: isPass, hasRemoveAds: hasRemoveAds)
        }

        /// The board starts and the player taps (notePlay), then the level ends at `time`.
        mutating func end(_ end: LevelEnd, at time: TimeInterval) -> AdDecision {
            history.recordPlay()
            switch end {
            case .journeyWon(let level, _, _): highestFinished = max(highestFinished, level)
            case .rainOver: rainRuns += 1
            case .dailyWon, .journeyLost, .dailyLost: break
            }
            let decision = AdPacer.interstitial(trigger: end.adTrigger, context: context(end.adLevel, at: time),
                                                history: history, rules: rules)
            if decision == .show {
                history.recordInterstitial(at: time)
                shown += 1
            }
            return decision
        }

        mutating func rewarded(at time: TimeInterval) {
            history.recordRewarded(at: time)
        }
    }

    func testAD01_noAdInLevelsOneToThree() {
        var player = Timeline()
        for level in 1...3 {
            XCTAssertEqual(player.end(.journeyWon(level: level, stars: 3, goldCandies: 0), at: Double(level) * 100),
                           .skip(.goodwillLevels))
        }
        XCTAssertEqual(player.end(.journeyLost(level: 3), at: 1_000), .skip(.goodwillLevels))
        XCTAssertFalse(AdPacer.banner(context: player.context(3, at: 1_000), rules: player.rules).shouldShow)
    }

    func testAD02_firstAdAfterLevelFour() {
        var player = Timeline()
        player.highestFinished = 3
        XCTAssertEqual(player.end(.journeyWon(level: 4, stars: 3, goldCandies: 0), at: 500), .show)
    }

    func testAD03_twoWinsWithinSixtySecondsGiveOneAd() {
        var player = Timeline()
        player.highestFinished = 4
        XCTAssertEqual(player.end(.journeyWon(level: 5, stars: 3, goldCandies: 0), at: 1_000), .show)
        XCTAssertEqual(player.end(.journeyWon(level: 6, stars: 3, goldCandies: 0), at: 1_050), .skip(.tooSoon))
        XCTAssertEqual(player.shown, 1)
    }

    func testAD04_AD05_denseFromLevelFifteen() {
        var every45 = Timeline()
        every45.highestFinished = 14
        for index in 0..<4 {
            XCTAssertEqual(every45.end(.journeyWon(level: 15 + index, stars: 3, goldCandies: 0), at: 1_000 + Double(index) * 45),
                           .show, "AD-04 win \(index)")
        }
        var every30 = Timeline()
        every30.highestFinished = 14
        var decisions: [Bool] = []
        for index in 0..<6 {
            decisions.append(every30.end(.journeyWon(level: 15 + index, stars: 3, goldCandies: 0),
                                         at: 1_000 + Double(index) * 30).shouldShow)
        }
        XCTAssertEqual(decisions, [true, false, true, false, true, false], "AD-05 every second one")
    }

    func testAD06_noInterstitialWithinSixtySecondsOfRewarded() {
        var player = Timeline()
        player.highestFinished = 20
        player.rewarded(at: 1_000)
        XCTAssertEqual(player.end(.journeyWon(level: 21, stars: 3, goldCandies: 0), at: 1_059), .skip(.afterRewarded))
        XCTAssertEqual(player.end(.journeyWon(level: 22, stars: 3, goldCandies: 0), at: 1_061), .show)
    }

    func testAD07_giveUpShowsAdIfTimeAllows() {
        var player = Timeline()
        player.highestFinished = 8
        XCTAssertEqual(player.end(.journeyLost(level: 9), at: 1_000), .show)
        XCTAssertEqual(player.end(.journeyLost(level: 9), at: 1_030), .skip(.tooSoon))
        // Third loss after 2 rescues: no offer is left, so the loss is a level end with the same rule.
        XCTAssertNil(RescueRules.offer(isRain: false, revivesUsed: 2, padCount: nil, game: game, ads: player.rules))
        XCTAssertEqual(player.end(.journeyLost(level: 9), at: 1_100), .show)
    }

    func testAD08_rescueNeverShowsAnInterstitial() {
        let player = Timeline()
        let decision = AdPacer.interstitial(trigger: .levelRevived, context: player.context(30, at: 9_999),
                                            history: AdHistory(), rules: player.rules)
        XCTAssertEqual(decision, .skip(.levelContinues))
    }

    func testAD09_bannerFromLevelSixSpaceFromLevelOne() {
        let player = Timeline()
        XCTAssertTrue(AdPacer.reservesBannerSpace(isPass: false, hasRemoveAds: false))
        XCTAssertFalse(AdPacer.banner(context: player.context(5, at: 0), rules: player.rules).shouldShow)
        XCTAssertTrue(AdPacer.banner(context: player.context(6, at: 0), rules: player.rules).shouldShow)
    }

    func testAD10_AD11_appOpen() {
        let player = Timeline()
        let context = player.context(10, at: 100_000)
        let rules = player.rules
        XCTAssertEqual(AdPacer.appOpen(awaySeconds: 14_400, dayNumber: 2, context: context, history: AdHistory(), rules: rules), .show)
        XCTAssertEqual(AdPacer.appOpen(awaySeconds: 14_400, dayNumber: 1, context: context, history: AdHistory(), rules: rules),
                       .skip(.tooEarlyInLife))
        XCTAssertEqual(AdPacer.appOpen(awaySeconds: 3_600, dayNumber: 3, context: context, history: AdHistory(), rules: rules),
                       .skip(.notAwayLongEnough))
        XCTAssertEqual(AdPacer.appOpen(awaySeconds: nil, dayNumber: 5, context: context, history: AdHistory(), rules: rules),
                       .skip(.appLaunch), "AD-11 cold start")
        XCTAssertEqual(AdPacer.interstitial(trigger: .appLaunch, context: context, history: AdHistory(), rules: rules),
                       .skip(.appLaunch))
    }

    func testAD15_replayDoesNotBringBackTheAdFreeStart() {
        var player = Timeline()
        player.highestFinished = 20
        XCTAssertEqual(player.end(.journeyWon(level: 2, stars: 3, goldCandies: 0), at: 1_000), .show)
        XCTAssertTrue(AdPacer.banner(context: player.context(2, at: 1_000), rules: player.rules).shouldShow)
        XCTAssertEqual(AdPacer.requiredGap(progressLevel: player.progress(2), rules: player.rules), 40)
    }

    func testAD16_candyRainEnd() {
        var withoutKeepGoing = Timeline()
        withoutKeepGoing.highestFinished = 20
        XCTAssertEqual(withoutKeepGoing.end(.rainOver(score: 900, waves: 2), at: 1_000), .show)
        // A second run ending 20 s later: never two in a row / too soon.
        XCTAssertFalse(withoutKeepGoing.end(.rainOver(score: 300, waves: 1), at: 1_020).shouldShow)

        var withKeepGoing = Timeline()
        withKeepGoing.highestFinished = 20
        withKeepGoing.rewarded(at: 1_000)   // "Keep going" was watched
        XCTAssertEqual(withKeepGoing.end(.rainOver(score: 900, waves: 3), at: 1_030), .skip(.afterRewarded))
        XCTAssertEqual(withKeepGoing.end(.rainOver(score: 900, waves: 3), at: 1_200), .show, "if the time allows")

        // Rain runs count toward the ad-free start for players who only play Candy Rain.
        var rainOnly = Timeline()
        let first = (1...4).map { rainOnly.end(.rainOver(score: 100, waves: 1), at: Double($0) * 1_000).shouldShow }
        XCTAssertEqual(first, [false, false, false, true])
    }

    // MARK: IAP rules (the parts that are pure)

    func testIAP02_IAP06_adFreePlayers() {
        var pass = Timeline()
        pass.highestFinished = 30
        pass.isPass = true
        XCTAssertEqual(pass.end(.journeyWon(level: 31, stars: 3, goldCandies: 0), at: 1_000), .skip(.pass))
        XCTAssertFalse(AdPacer.banner(context: pass.context(31, at: 1_000), rules: pass.rules).shouldShow)
        XCTAssertFalse(AdPacer.reservesBannerSpace(isPass: true, hasRemoveAds: false))

        var forever = Timeline()
        forever.highestFinished = 30
        forever.hasRemoveAds = true
        XCTAssertEqual(forever.end(.journeyWon(level: 31, stars: 3, goldCandies: 0), at: 1_000), .skip(.removeAds))
        XCTAssertEqual(AdPacer.appOpen(awaySeconds: 20_000, dayNumber: 3, context: forever.context(nil, at: 1_000),
                                       history: AdHistory(), rules: forever.rules), .skip(.removeAds))
        XCTAssertTrue(AdPacer.rewarded(rules: forever.rules).shouldShow, "rewarded offers stay")
    }

    func testIAP03_passGiftOncePerDay() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let economy = Economy(save: SaveStore(folder: folder), config: RemoteConfig(hostedURL: nil), analytics: ConsoleAnalytics())
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(economy.claimPassGift(isPass: true, now: day), 100)
        XCTAssertEqual(economy.claimPassGift(isPass: true, now: day), 0)
        XCTAssertEqual(economy.freeHintsLeft(isPass: true, now: day), 3)
        XCTAssertEqual(economy.claimPassGift(isPass: true, now: day.addingTimeInterval(86_400)), 100)
        XCTAssertEqual(economy.claimPassGift(isPass: false, now: day.addingTimeInterval(2 * 86_400)), 0, "IAP-05")
    }

    func testIAP07_coinPackPaidExactlyOnce() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let save = SaveStore(folder: folder)
        let economy = Economy(save: save, config: RemoteConfig(hostedURL: nil), analytics: ConsoleAnalytics())
        let start = economy.coins
        XCTAssertTrue(economy.grantPurchasedCoins(1_200, transactionID: "t1"))
        XCTAssertTrue(economy.grantPurchasedCoins(1_200, transactionID: "t1"), "the same transaction again after a crash")
        XCTAssertEqual(economy.coins, start + 1_200)
        let reopened = SaveStore(folder: folder)
        XCTAssertEqual(reopened.data.coins, start + 1_200, "on disk before the transaction is finished")
    }
}
