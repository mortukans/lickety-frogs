import Foundation

/// One entry of levels.json. Fields: 04_LEVELS/schema.md. Load with `LevelStore<FrogLevel>()` from GameKitLite.
struct FrogLevel: Decodable, Identifiable {
    enum Tag: String, Decodable {
        case hard
        case superHard = "super"

        /// Coins for the win are multiplied by this.
        var coinFactor: Int { return self == .superHard ? 3 : 2 }
    }

    let id: Int
    let world: Int
    let title: String
    let pic: String
    let grid: [String]
    let queues: [String]
    let pads: Int
    let snail: Int?
    let lock: Int?
    let hard: Tag?
    /// gold, ice, mystery, pair, sleepy, snail or key: show the twist card before this level, once.
    let intro: String?
    let sol: String
    let diff: Int

    var definition: LevelDefinition {
        return LevelDefinition(grid: grid, queues: queues, pads: pads, snail: snail ?? 0, lock: lock)
    }

    /// Line indexes to tap, letting the board settle in between. Used by the tutorial arrow and by tests.
    var solution: [Int] { return sol.compactMap { $0.wholeNumberValue } }

    static let worlds = ["Lily Pond", "Candy Swamp", "Mushroom Marsh", "Coral Lagoon", "Moonlit Bog", "Sky Pond"]
}

/// The four boosters. Raw values are the keys in SaveData.boosters and in remote_config.json.
enum FrogBooster: String, CaseIterable, Identifiable {
    case hint, pad, shuffle, lick

    var id: String { return rawValue }
    /// Finishing the level before this one opens the booster, with 2 free pieces.
    var opensAtLevel: Int {
        switch self {
        case .hint: return 4
        case .pad: return 7
        case .shuffle: return 12
        case .lick: return 16
        }
    }
    /// Starting price in coins. The live value belongs in remote_config.json.
    var price: Int {
        switch self {
        case .hint: return 60
        case .pad: return 150
        case .shuffle: return 120
        case .lick: return 200
        }
    }
    var imageName: String {
        switch self {
        case .hint: return "hint"
        case .pad: return "boost_pad"
        case .shuffle: return "boost_shuffle"
        case .lick: return "boost_lick"
        }
    }
}
