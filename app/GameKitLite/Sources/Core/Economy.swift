import Combine
import Foundation

enum HintSource: String {
    case passFree = "pass_free"
    case inventory
    case coins
}

/// Coins, boosters, gifts, hints and the daily puzzle streak. All amounts come from RemoteConfig.
@MainActor
final class Economy: ObservableObject {
    static let hintKey = "hint"

    private let save: SaveStore
    private let config: RemoteConfig
    private let analytics: AnalyticsLogging
    private var saveWatcher: AnyCancellable?

    init(save: SaveStore, config: RemoteConfig, analytics: AnalyticsLogging) {
        self.save = save
        self.config = config
        self.analytics = analytics
        saveWatcher = save.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        if !save.data.startCoinsGiven {
            let start = config.values.economy.startCoins
            save.update { data in
                data.startCoinsGiven = true
                data.coins += start
            }
        }
    }

    private var rules: EconomyRules { return config.values.economy }

    // MARK: Coins

    var coins: Int { return save.data.coins }

    func addCoins(_ amount: Int, source: String) {
        guard amount > 0 else { return }
        save.update { $0.coins += amount }
        analytics.log(.coinsEarned(amount: amount, source: source))
    }

    func canAfford(_ amount: Int) -> Bool {
        return save.data.coins >= amount
    }

    /// Returns false and changes nothing if there are not enough coins.
    @discardableResult
    func spendCoins(_ amount: Int, item: String) -> Bool {
        guard amount >= 0, save.data.coins >= amount else { return false }
        save.update { $0.coins -= amount }
        analytics.log(.coinsSpent(amount: amount, item: item))
        return true
    }

    /// Coins for a win. The first win pays in full; a replay pays only for stars that are new.
    func coinsForWin(level: Int, stars: Int) -> Int {
        let oldStars = save.data.stars[level]
        let newStars = max(0, stars - (oldStars ?? 0))
        let base = oldStars == nil ? rules.winCoins : 0
        return base + newStars * rules.coinsPerStar
    }

    /// Saves the win and returns the coins earned, so the result screen can offer to double them.
    @discardableResult
    func recordJourneyWin(level: Int, stars: Int) -> Int {
        let earned = coinsForWin(level: level, stars: stars)
        save.update { data in
            data.stars[level] = max(stars, data.stars[level] ?? 0)
            data.highestLevelFinished = max(level, data.highestLevelFinished)
        }
        addCoins(earned, source: "level_win")
        return earned
    }

    /// Returns true for a new best score.
    @discardableResult
    func recordEndlessRun(mode: String, score: Int) -> Bool {
        let isBest = score > (save.data.bestScores[mode] ?? 0)
        save.update { data in
            data.endlessRunsFinished += 1
            if isBest { data.bestScores[mode] = score }
        }
        analytics.log(.endlessFinished(score: score))
        return isBest
    }

    // MARK: Boosters and hints

    func count(of booster: String) -> Int {
        return save.data.boosters[booster] ?? 0
    }

    func addBooster(_ booster: String, count: Int = 1) {
        guard count > 0 else { return }
        save.update { $0.boosters[booster, default: 0] += count }
    }

    @discardableResult
    func useBooster(_ booster: String, level: Int) -> Bool {
        guard count(of: booster) > 0 else { return false }
        save.update { $0.boosters[booster, default: 0] -= 1 }
        analytics.log(.boosterUsed(name: booster, level: level))
        return true
    }

    func freeHintsLeft(isPass: Bool, now: Date = Date()) -> Int {
        guard isPass else { return 0 }
        let usedToday = save.data.freeHintsKey >= DayClock.key(for: now) ? save.data.freeHintsUsed : 0
        return max(0, rules.passFreeHintsPerDay - usedToday)
    }

    /// Takes a hint from the best source. Returns nil when the player has none and cannot pay: then offer a rewarded ad.
    func useHint(level: Int, isPass: Bool, now: Date = Date()) -> HintSource? {
        let source: HintSource
        if freeHintsLeft(isPass: isPass, now: now) > 0 {
            let today = DayClock.key(for: now)
            save.update { data in
                if today > data.freeHintsKey {
                    data.freeHintsKey = today
                    data.freeHintsUsed = 0
                }
                data.freeHintsUsed += 1
            }
            source = .passFree
        } else if count(of: Economy.hintKey) > 0 {
            save.update { $0.boosters[Economy.hintKey, default: 0] -= 1 }
            source = .inventory
        } else if spendCoins(rules.hintCost, item: "hint") {
            source = .coins
        } else {
            return nil
        }
        analytics.log(.hintUsed(level: level, source: source.rawValue))
        return source
    }

    // MARK: Gifts

    func isDailyGiftReady(now: Date = Date()) -> Bool {
        // Keys are "2026-12-22": later days compare as greater. A clock set back pays nothing.
        return DayClock.key(for: now) > save.data.lastGiftKey
    }

    var nextGiftCoins: Int {
        let gifts = rules.dailyGiftCoins
        guard !gifts.isEmpty else { return 0 }
        return gifts[save.data.giftIndex % gifts.count]
    }

    /// Pays today's gift once. Returns the amount, or 0 if it was already taken.
    /// For "gift x2" pay the same amount again with addCoins after the rewarded ad.
    func claimDailyGift(now: Date = Date()) -> Int {
        guard isDailyGiftReady(now: now) else { return 0 }
        let amount = nextGiftCoins
        let today = DayClock.key(for: now)
        save.update { data in
            data.lastGiftKey = today
            data.giftIndex += 1
        }
        addCoins(amount, source: "daily_gift")
        return amount
    }

    /// The pass holder's daily coins. Returns 0 if not a pass holder or already paid today.
    func claimPassGift(isPass: Bool, now: Date = Date()) -> Int {
        let today = DayClock.key(for: now)
        guard isPass, today > save.data.lastPassGiftKey else { return 0 }
        save.update { $0.lastPassGiftKey = today }
        addCoins(rules.passDailyCoins, source: "pass_gift")
        return rules.passDailyCoins
    }

    // MARK: Daily puzzle

    func isDailyDone(now: Date = Date()) -> Bool {
        return save.data.dailyDoneKeys.contains(DayClock.key(for: now))
    }

    /// The streak to show: it is broken when neither today nor yesterday was solved.
    func currentStreak(now: Date = Date()) -> Int {
        let done = save.data.dailyDoneKeys
        let alive = done.contains(DayClock.key(for: now)) || done.contains(DayClock.yesterdayKey(before: now))
        return alive ? save.data.dailyStreak : 0
    }

    /// Someone set the clock far ahead, took the gifts and set it back: without this nothing would be paid until that
    /// day. Days later than tomorrow become today (tomorrow is allowed: flying west) and are put aside, because the
    /// date may also be wrong only now (far back): each one returns as soon as its day is here, so no day pays twice
    /// and no solved picture is lost. Call at the start and when the app comes back.
    func repairFutureDays(now: Date = Date()) {
        let today = DayClock.key(for: now)
        let limit = DayClock.key(for: DayClock.calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        let before = save.value(DaysAside.self, key: DaysAside.key) ?? DaysAside()
        var aside = before
        let known = save.data.dailyDoneKeys
        let returning = aside.solved.filter { $0 <= today && !known.contains($0) }
        let future = known.filter { $0 > limit }
        func repair(_ kind: String, _ key: inout String, _ used: inout Int) {
            if key > limit {
                aside.paid.append(PaidDay(kind: kind, key: key, used: used))
                key = today
            }
            let here = aside.paid.filter { $0.kind == kind && $0.key <= today }
            guard let last = here.max(by: { ($0.key, $0.used) < ($1.key, $1.used) }) else { return }
            aside.paid.removeAll { $0.kind == kind && $0.key <= today }
            guard last.key >= key else { return }
            used = last.key > key ? last.used : max(used, last.used)
            key = last.key
        }
        save.update { data in
            var once = 0
            repair("gift", &data.lastGiftKey, &once)
            repair("pass", &data.lastPassGiftKey, &once)
            repair("hints", &data.freeHintsKey, &data.freeHintsUsed)
            if !returning.isEmpty || !future.isEmpty {
                data.dailyDoneKeys = known.filter { $0 <= limit } + returning
                data.dailyStreak = Economy.streak(endingWith: data.dailyDoneKeys)
            }
        }
        aside.solved = aside.solved.filter { $0 > today } + future
        if aside != before { save.setValue(aside, key: DaysAside.key) }
    }

    /// Days in a row up to the latest solved one.
    private static func streak(endingWith keys: [String]) -> Int {
        let done = Set(keys)
        guard let latest = keys.max() else { return 0 }
        let parts = latest.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, var day = DayClock.calendar.date(
            from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) else { return 1 }
        var count = 0
        while done.contains(DayClock.key(for: day)) {
            count += 1
            guard let previous = DayClock.calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    @discardableResult
    func recordDailyWin(now: Date = Date()) -> Int {
        guard !isDailyDone(now: now) else { return save.data.dailyStreak }
        let today = DayClock.key(for: now)
        let yesterday = DayClock.yesterdayKey(before: now)
        save.update { data in
            data.dailyStreak = data.dailyDoneKeys.contains(yesterday) ? data.dailyStreak + 1 : 1
            data.dailyDoneKeys.append(today)
        }
        analytics.log(.dailyFinished(streak: save.data.dailyStreak))
        return save.data.dailyStreak
    }

    // MARK: Purchases

    /// Pays out a coin pack exactly once. Returns true when the coins are safely on disk.
    func grantPurchasedCoins(_ amount: Int, transactionID: String) -> Bool {
        if save.data.grantedTransactions.contains(transactionID) {
            return save.flush()
        }
        save.update { data in
            data.grantedTransactions.append(transactionID)
            data.coins += amount
        }
        analytics.log(.coinsEarned(amount: amount, source: "purchase"))
        return save.flush()
    }
}

/// "gift", "pass" or "hints" of one day, and how many of them were used.
struct PaidDay: Codable, Equatable {
    var kind: String
    var key: String
    var used: Int
}

/// Days later than the phone's date (see Economy.repairFutureDays).
struct DaysAside: Codable, Equatable {
    static let key = "kit.daysAside"
    var solved: [String] = []
    var paid: [PaidDay] = []
}
