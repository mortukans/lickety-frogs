import Foundation

/// The game's own save values that GameSettings/SaveData do not have. Stored in SaveData.blobs["lf.prefs"].
/// Read it anywhere with `LFPrefs.read(save)`; the play field reads `calmMotion`, `boldCandy` and `hat`.
struct LFPrefs: Codable, Equatable {
    static let key = "lf.prefs"

    var calmMotion = false
    var boldCandy = false
    /// A hat tried once with a rewarded ad. Worn for one level, then cleared.
    var tryHat = ""
    /// Twist cards already shown (field `intro` of a level).
    var seenTwists: [String] = []
    /// Boosters whose "New booster" card was shown and whose free pieces were given.
    var seenBoosters: [String] = []
    /// Levels whose gift (every 10 levels) was paid.
    var giftLevels: [Int] = []
    /// Levels won in a row without a rescue.
    var firstTryStreak = 0
    /// Number of tutorial coach steps finished: 1, 2, 3.
    var coachDone: [Int] = []
    /// Full screen ads seen, for the paywall that comes by itself once after the third.
    var paywallShownAlone = false
    /// The card after level 300 was shown.
    var finaleShown = false

    init() {}

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        calmMotion = try box.decodeIfPresent(Bool.self, forKey: .calmMotion) ?? false
        boldCandy = try box.decodeIfPresent(Bool.self, forKey: .boldCandy) ?? false
        tryHat = try box.decodeIfPresent(String.self, forKey: .tryHat) ?? ""
        seenTwists = try box.decodeIfPresent([String].self, forKey: .seenTwists) ?? []
        seenBoosters = try box.decodeIfPresent([String].self, forKey: .seenBoosters) ?? []
        giftLevels = try box.decodeIfPresent([Int].self, forKey: .giftLevels) ?? []
        firstTryStreak = try box.decodeIfPresent(Int.self, forKey: .firstTryStreak) ?? 0
        coachDone = try box.decodeIfPresent([Int].self, forKey: .coachDone) ?? []
        paywallShownAlone = try box.decodeIfPresent(Bool.self, forKey: .paywallShownAlone) ?? false
        finaleShown = try box.decodeIfPresent(Bool.self, forKey: .finaleShown) ?? false
    }

    @MainActor
    static func read(_ save: SaveStore) -> LFPrefs {
        return save.value(LFPrefs.self, key: LFPrefs.key) ?? LFPrefs()
    }

    @MainActor
    static func change(_ save: SaveStore, _ edit: (inout LFPrefs) -> Void) {
        var prefs = read(save)
        edit(&prefs)
        save.setValue(prefs, key: LFPrefs.key)
    }

    /// The hat every pad frog wears now: the tried one first, else the chosen one.
    @MainActor
    static func hat(_ save: SaveStore, isPass: Bool) -> String {
        let prefs = read(save)
        if !prefs.tryHat.isEmpty { return prefs.tryHat }
        // The Gold crown belongs to the pass and comes off when the pass ends (R01 B-009).
        let worn = save.data.selectedSkin
        return worn == "crown" && !isPass ? "" : worn
    }
}

/// The 8 hats. Crown comes only with the pass.
struct LFHat: Identifiable, Equatable {
    let id: String
    let price: Int

    var isPassOnly: Bool { return id == "crown" }
    var name: String { return L("hats.\(id)") }

    static let all: [LFHat] = [
        LFHat(id: "flower", price: 400), LFHat(id: "party", price: 600), LFHat(id: "beanie", price: 900),
        LFHat(id: "propeller", price: 1200), LFHat(id: "chef", price: 1500), LFHat(id: "top", price: 2000),
        LFHat(id: "wizard", price: 2600), LFHat(id: "crown", price: 0),
    ]
}

/// Launch arguments for previews, UI tests and store screenshots. Written in docs/LAUNCH-ARGS.md.
/// UserDefaults reads `-name value` pairs from the arguments by itself.
struct LFLaunch {
    let isPreview: Bool
    let screen: String?
    let level: Int?
    let coins: Int?
    let stars: Int?
    let kind: String?
    let plan: String?
    let world: Int?
    let skipSplash: Bool
    /// Tutorial step 1-3 with `-screen onboarding` (prototype `goto('onboarding',{step})`).
    let step: Int?
    /// `-mode rain` / `-mode daily` with `-screen play` (same as `-kind`).
    let mode: String?
    /// No twist or new-booster card before the level.
    let noIntro: Bool
    let fresh: Bool
    /// Debug builds only: behaves like flight mode for the store and the stand-in ads.
    let isOffline: Bool

    static let current = LFLaunch()

    init(arguments given: [String] = ProcessInfo.processInfo.arguments, defaults: UserDefaults = .standard) {
        #if DEBUG
        let arguments = given
        #else
        let arguments: [String] = []   // test switches do nothing in the store build
        #endif
        func value(_ name: String) -> String? {
            if let index = arguments.firstIndex(of: "-\(name)"), arguments.indices.contains(index + 1) {
                return arguments[index + 1]
            }
            return nil
        }
        isPreview = arguments.contains("-preview")
        screen = value("screen")?.lowercased()
        level = value("level").flatMap { Int($0) }
        coins = value("coins").flatMap { Int($0) }
        stars = value("stars").flatMap { Int($0) }
        kind = value("kind")?.lowercased()
        plan = value("plan")?.lowercased()
        world = value("world").flatMap { Int($0) }
        skipSplash = arguments.contains("-skipSplash") || screen != nil
        step = value("step").flatMap { Int($0) }
        mode = value("mode")?.lowercased()
        noIntro = arguments.contains("-nointro")
        fresh = arguments.contains("-fresh")
        isOffline = arguments.contains("-offline")
    }
}
