import Foundation

/// Every number the money rules use. The defaults are the values in STANDARD.md.
/// `remote_config.json` carries the same numbers under "ads", so they can be changed without an update.
struct AdRules: Codable, Equatable {
    /// Switches, so one ad type can be turned off without an app update.
    var interstitialsEnabled: Bool = true
    var bannersEnabled: Bool = true
    var appOpenEnabled: Bool = true
    var rewardedEnabled: Bool = true

    /// First level whose end may show an interstitial. Also the start for app-open ads.
    var firstAdLevel: Int = 4
    /// Seconds since the last full-screen ad, from `firstAdLevel`.
    var minGapSeconds: Double = 60
    /// From this level the shorter gap below is used.
    var denseFromLevel: Int = 15
    var denseMinGapSeconds: Double = 40
    /// No interstitial for this long after a rewarded ad, at any level.
    var afterRewardedGapSeconds: Double = 60
    /// Finished games (picture won or lost, Candy Rain over) from one interstitial to the next, counting the
    /// game that ends with the ad. 1 = every game (only the time gaps apply).
    var gamesBetweenInterstitials: Int = 1
    /// From this level the count below is used instead.
    var denseGamesFromLevel: Int = 15
    var denseGamesBetweenInterstitials: Int = 1

    var bannerFromLevel: Int = 6

    var appOpenAwaySeconds: Double = 7_200
    /// Day 1 is the install day.
    var appOpenFromDay: Int = 2

    /// Rewarded "keep going" offers in one endless run.
    var endlessContinuesPerRun: Int = 1
    /// When true, a finished endless run counts like a finished level for the "first levels are free" rule.
    /// Without it, someone who only plays the endless mode would never see an ad.
    var endlessRunsCountAsLevels: Bool = true

    /// Guards against a typing mistake in the hosted file. A bad file can make ads rarer, not abusive.
    func sanitised() -> AdRules {
        var copy = self
        copy.firstAdLevel = max(2, copy.firstAdLevel)
        copy.minGapSeconds = max(30, copy.minGapSeconds)
        copy.denseFromLevel = max(copy.firstAdLevel, copy.denseFromLevel)
        copy.denseMinGapSeconds = max(30, copy.denseMinGapSeconds)
        copy.afterRewardedGapSeconds = max(30, copy.afterRewardedGapSeconds)
        copy.gamesBetweenInterstitials = max(1, copy.gamesBetweenInterstitials)
        copy.denseGamesFromLevel = max(copy.firstAdLevel, copy.denseGamesFromLevel)
        copy.denseGamesBetweenInterstitials = max(1, copy.denseGamesBetweenInterstitials)
        copy.bannerFromLevel = max(2, copy.bannerFromLevel)
        copy.appOpenAwaySeconds = max(1_800, copy.appOpenAwaySeconds)
        copy.appOpenFromDay = max(2, copy.appOpenFromDay)
        copy.endlessContinuesPerRun = max(0, copy.endlessContinuesPerRun)
        return copy
    }
}
