import Foundation

/// The numbers of this game that must be changeable without an update: the "game" block of remote_config.json.
/// To use it, add `var game: FrogRules = FrogRules()` to `RemoteConfigValues` in GameKitLite/Sources/Core/RemoteConfig.swift.
struct FrogRules: Codable, Equatable {
    var boosterPrices: [String: Int] = ["hint": 60, "pad": 150, "shuffle": 120, "lick": 200]
    var boosterOpensAtLevel: [String: Int] = ["hint": 4, "pad": 7, "shuffle": 12, "lick": 16]
    var boosterStartPieces: Int = 2
    var boosterBoxPrice: Int = 900
    var rescueCoins: Int = 250
    var rescuesPerLevel: Int = 2
    var hardCoinFactor: Int = 2
    var superHardCoinFactor: Int = 3
    var goldCandyCoins: Int = 5
    var giftEveryLevels: Int = 10
    var giftCoins: Int = 150
    var dailyPictureCoins: Int = 80
    var freeCoinsPerAd: Int = 60
    var rainPointsPerCandy: Int = 10
    var rainPointsPerCoin: Int = 60
    var rainMaxCoins: Int = 300
    /// Show the No-Ads Pass once by itself after this many full screen ads.
    var paywallAfterAds: Int = 3
}
