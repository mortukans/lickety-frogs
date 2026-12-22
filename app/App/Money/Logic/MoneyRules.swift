import Foundation

// Pure money rules of Lickety Frogs: no SDK, no clock, no storage. Unit tested in GameTests/MoneyTests.swift.
// The numbers come from RemoteConfigValues.game (FrogRules) and .economy (EconomyRules).

// MARK: Level end

/// How a level, a Daily Picture or a Candy Rain run ended. Screens pass it to `MoneyFlow.levelEnded`.
enum LevelEnd: Equatable {
    case journeyWon(level: Int, stars: Int, goldCandies: Int)
    case dailyWon(stars: Int, goldCandies: Int)
    /// "Give up" after a loss, or a loss with no rescue left.
    case journeyLost(level: Int)
    case dailyLost
    case rainOver(score: Int, waves: Int)

    /// Where the ad rules are asked. A rescue is not a level end: it never calls `levelEnded` (AD-08).
    var adTrigger: AdTrigger {
        switch self {
        case .journeyWon, .dailyWon: return .levelWon
        case .journeyLost, .dailyLost: return .levelFailed
        case .rainOver: return .endlessGameOver
        }
    }

    /// The journey level for the ad rules. Daily and Candy Rain go by overall progress (nil).
    var adLevel: Int? {
        switch self {
        case .journeyWon(let level, _, _), .journeyLost(let level): return level
        case .dailyWon, .dailyLost, .rainOver: return nil
        }
    }

    var isWin: Bool {
        switch self {
        case .journeyWon, .dailyWon: return true
        case .journeyLost, .dailyLost, .rainOver: return false
        }
    }

    var isRain: Bool {
        if case .rainOver = self { return true }
        return false
    }
}

// MARK: Coins

struct WinPayout: Equatable {
    /// Level coins after the Hard / Super hard factor.
    var level: Int
    /// Gold candies, never multiplied.
    var gold: Int
    var total: Int { return level + gold }
}

enum FrogPayout {
    static func factor(_ tag: FrogLevel.Tag?, game: FrogRules) -> Int {
        switch tag {
        case .none: return 1
        case .some(.hard): return max(1, game.hardCoinFactor)
        case .some(.superHard): return max(1, game.superHardCoinFactor)
        }
    }

    /// The first win pays winCoins + coinsPerStar per star; a replay pays only stars that are new (kit behaviour).
    /// Hard levels multiply that by 2, Super hard by 3. Gold candies pay 5 each on top, every time.
    static func journeyWin(stars: Int, oldStars: Int?, tag: FrogLevel.Tag?, goldCandies: Int,
                           economy: EconomyRules, game: FrogRules) -> WinPayout {
        let newStars = max(0, stars - (oldStars ?? 0))
        let base = (oldStars == nil ? economy.winCoins : 0) + newStars * economy.coinsPerStar
        return WinPayout(level: base * factor(tag, game: game), gold: max(0, goldCandies) * game.goldCandyCoins)
    }

    static func dailyWin(goldCandies: Int, game: FrogRules) -> WinPayout {
        return WinPayout(level: game.dailyPictureCoins, gold: max(0, goldCandies) * game.goldCandyCoins)
    }

    /// Candy Rain: score / 60, at most 300.
    static func rainCoins(score: Int, game: FrogRules) -> Int {
        guard game.rainPointsPerCoin > 0 else { return 0 }
        return min(game.rainMaxCoins, max(0, score) / game.rainPointsPerCoin)
    }
}

// MARK: Gifts

enum GiftSource: Equatable {
    /// The first win of every 10th level.
    case level(Int)
    /// Every 7th day of the Daily Picture streak.
    case dailyWeek(streak: Int)
}

struct GiftInput: Equatable {
    var coins: Int
    var boosters: [FrogBooster: Int]
    var source: GiftSource
}

enum GiftSchedule {
    static func isGiftLevel(_ level: Int, every: Int) -> Bool {
        return every > 0 && level > 0 && level % every == 0
    }

    /// The level whose first win brings the next gift. `nextLevel` is the level the player plays next.
    static func nextGiftLevel(nextLevel: Int, every: Int) -> Int {
        guard every > 0 else { return 0 }
        let level = max(1, nextLevel)
        let done = (level - 1) % every
        return level - done + every - 1
    }

    /// How many levels of the current group of ten are done, for the home gift bar.
    static func doneInGroup(nextLevel: Int, every: Int) -> Int {
        guard every > 0 else { return 0 }
        return (max(1, nextLevel) - 1) % every
    }

    /// The gifts alternate: odd gifts bring an extra pad and a hint, even gifts a Big Lick and a shuffle.
    /// - Parameter number: 1 for the first gift ever.
    static func boosters(forGift number: Int) -> [FrogBooster: Int] {
        return number % 2 == 1 ? [.pad: 1, .hint: 1] : [.lick: 1, .shuffle: 1]
    }
}

// MARK: Daily Picture week

struct DailySlot: Equatable {
    var day: Int
    var isDone: Bool
    var isGift: Bool
}

enum DailyWeek {
    /// The 7 stars under the Daily Picture. The 7th is the gift.
    static func slots(streak: Int, doneToday: Bool) -> [DailySlot] {
        let inWeek = streak % 7
        return (0..<7).map { index in
            let done = index < inWeek || (doneToday && inWeek == 0 && streak > 0)
            return DailySlot(day: index + 1, isDone: done, isGift: index == 6)
        }
    }

    static func isGiftDay(streak: Int) -> Bool {
        return streak > 0 && streak % 7 == 0
    }
}

// MARK: Rescue

struct RescueOffer: Equatable {
    var canWatchAd: Bool
    /// nil in Candy Rain: "Keep going" is ad only.
    var coinPrice: Int?
    var isRainKeepGoing: Bool
}

enum RescueRules {
    /// - Parameters:
    ///   - revivesUsed: `PlaySession.revives`.
    ///   - padCount: pads in play now, if the caller knows; the rescue adds one and the pond has at most 7.
    static func offer(isRain: Bool, revivesUsed: Int, padCount: Int?, game: FrogRules, ads: AdRules) -> RescueOffer? {
        if let pads = padCount, pads >= BoardState.maxPadsInPlay { return nil }
        if isRain {
            guard ads.rewardedEnabled, revivesUsed < ads.endlessContinuesPerRun else { return nil }
            return RescueOffer(canWatchAd: true, coinPrice: nil, isRainKeepGoing: true)
        }
        guard revivesUsed < game.rescuesPerLevel else { return nil }
        return RescueOffer(canWatchAd: ads.rewardedEnabled, coinPrice: game.rescueCoins, isRainKeepGoing: false)
    }
}

// MARK: Rewarded result

enum RewardResult: Equatable {
    case earned
    case closedEarly
    case notAvailable

    /// Text to show; nil when the reward was given.
    var messageKey: String? {
        switch self {
        case .earned: return nil
        case .closedEarly: return "ad.early"
        case .notAvailable: return "ad.none"
        }
    }
}

// MARK: What money remembers

/// The game's own money facts, saved in SaveData.blobs["money"].
struct MoneyLedger: Codable, Equatable {
    static let saveKey = "money"

    /// Interstitials and app open ads really shown.
    var fullScreenAdsSeen = 0
    var paywallAutoShown = false
    var giftsGiven = 0
    /// Boosters whose 2 free pieces were given.
    var unlockedBoosters: [String] = []

    init() {}

    enum CodingKeys: String, CodingKey {
        case fullScreenAdsSeen, paywallAutoShown, giftsGiven, unlockedBoosters
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        fullScreenAdsSeen = try box.decodeIfPresent(Int.self, forKey: .fullScreenAdsSeen) ?? 0
        paywallAutoShown = try box.decodeIfPresent(Bool.self, forKey: .paywallAutoShown) ?? false
        giftsGiven = try box.decodeIfPresent(Int.self, forKey: .giftsGiven) ?? 0
        unlockedBoosters = try box.decodeIfPresent([String].self, forKey: .unlockedBoosters) ?? []
    }

    /// Counts a full-screen ad. Returns true exactly once: when the paywall should open by itself now.
    mutating func noteFullScreenAd(isAdFree: Bool, threshold: Int) -> Bool {
        fullScreenAdsSeen += 1
        guard threshold > 0, !isAdFree, !paywallAutoShown, fullScreenAdsSeen >= threshold else { return false }
        paywallAutoShown = true
        return true
    }
}
