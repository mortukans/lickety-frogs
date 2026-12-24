#if DEBUG
import Foundation

/// Launch arguments for round R03. Debug builds only: this file does not exist in a Release build.
///     -config {"ads":{"appOpenAwaySeconds":60}}   values over remote_config.json, as from a hosted file
///     -installedDaysAgo 1                         the app was installed yesterday
///     -finished 5                                 levels 1 to 5 are won, in the real save (without -preview)
///     -rewardLife 120                             a loaded reward ad is too old after 120 s
///     -noConsentAnswer 60                         Google does not answer for 60 s, as without internet
@MainActor
enum TestHooks {
    private static func value(_ name: String) -> String? {
        let list = ProcessInfo.processInfo.arguments
        guard let index = list.firstIndex(of: "-" + name), list.indices.contains(index + 1) else { return nil }
        return list[index + 1]
    }

    static func apply(to services: GameServices) {
        if let text = value("config"), let data = text.data(using: .utf8), let extra = RemoteConfig.dictionary(from: data) {
            services.config.overrideForTests(extra)
        }
        if let days = value("installedDaysAgo").flatMap({ Double($0) }) {
            services.save.update { $0.installedAt = Date().addingTimeInterval(-days * 86_400) }
        }
        if let finished = value("finished").flatMap({ Int($0) }), finished > services.save.data.highestLevelFinished {
            services.save.update { data in
                data.highestLevelFinished = finished
                data.tutorialDone = true
                for level in 1...finished { data.stars[level] = 3 }
            }
        }
        if let seconds = value("noConsentAnswer").flatMap({ Double($0) }) {
            services.consent.noAnswerUntil = Date().addingTimeInterval(seconds)
        }
        if let seconds = value("rewardLife").flatMap({ Double($0) }) {
            AdMobAdsManager.testRewardLifetime = seconds
        }
    }
}
#endif
