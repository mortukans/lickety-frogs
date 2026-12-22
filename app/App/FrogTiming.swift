import Foundation

/// Every duration of the play field, in seconds. The same numbers as "timing" and "physics" in tokens.json.
enum FrogTiming {
    static let hop = 0.330
    static let hopSquash = 0.060
    static let tickStart = 0.116
    static let tickFastest = 0.058
    static let ticksUntilFastest = 16
    /// A pause longer than this starts the speed-up again.
    static let streakPause = 0.620
    /// Part of a tick in which the tongue reaches its candy.
    static let tongueReach = 0.46
    static let candyRide = 0.170
    static let tongueRetract = 0.130
    static let burpPause = 0.230
    static let leaveHop = 0.430
    static let comboWord = 1.0
    static let winToPopup = 0.850
    static let loseToPopup = 1.100
    static let comboSteps = [12, 26, 44, 66, 95]
    /// Cells per second squared.
    static let fallGravity = 46.0
    static let fallBounce = 0.24

    /// Ticks get faster while licks follow each other: the first 4 keep the slow speed, full speed after 20 (play.js, `ruleTick`).
    /// `streak` counts this tick too. A tap that waits for a pad makes them 30 % faster still.
    static func tick(streak: Int, isTapWaiting: Bool) -> Double {
        let part = min(1, max(0, Double(streak - 4) / Double(ticksUntilFastest)))
        let base = tickStart + (tickFastest - tickStart) * part
        return isTapWaiting ? base * 0.7 : base
    }
}
