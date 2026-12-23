import CoreGraphics

/// Every duration of the play field, in seconds. The same numbers as `T` in play.js and "timing" / "physics" in tokens.json.
enum FrogTiming {
    static let hop: CGFloat = 0.330
    static let hopSquash: CGFloat = 0.060
    static let tickStart: CGFloat = 0.116
    static let tickFastest: CGFloat = 0.058
    static let ticksUntilFastest: CGFloat = 16
    /// A pause longer than this starts the speed-up again.
    static let streakPause: CGFloat = 0.620
    /// Part of a tick in which the tongue reaches its candy.
    static let tongueReach: CGFloat = 0.46
    static let candyRide: CGFloat = 0.170
    static let tongueRetract: CGFloat = 0.130
    static let burpPause: CGFloat = 0.230
    static let leaveHop: CGFloat = 0.430
    static let ring: CGFloat = 0.760
    static let comboWord: CGFloat = 1.0
    static let winConfetti: CGFloat = 0.850
    static let stuckToFail: CGFloat = 1.100
    /// Input is open from the start; the first lick waits for the picture to drop in.
    static let firstTick: CGFloat = 0.420
    static let comboSteps = [12, 26, 44, 66, 95]
    /// Cells per second squared.
    static let fallGravity: CGFloat = 46
    static let fallBounce: CGFloat = 0.24
    static let frogSpring: CGFloat = 420
    static let frogDamping: CGFloat = 15
    static let tongueSpring: CGFloat = 900
    static let tongueDamping: CGFloat = 26
    /// Longest step for the two springs above. 1/120 is safe for both.
    static let springStep: CGFloat = 1.0 / 120

    /// `ruleTick` in play.js: the first ticks keep the slow speed, full speed after 20 ticks without a pause.
    /// `streak` counts the ticks before this one. A tap that waits for a pad makes them 30 % faster.
    static func tick(streak: Int, isTapWaiting: Bool) -> CGFloat {
        let part = min(1, max(0, (CGFloat(streak) - 3) / ticksUntilFastest))
        let base = tickStart + (tickFastest - tickStart) * part
        return isTapWaiting ? base * 0.7 : base
    }
}
