import Combine
import Foundation

/// The Candy Rain score: 10 points per candy, plus 5 for every 8 candies in a row (at most +40).
/// A row breaks when 0.9 s pass without a candy. `play.js` line 149-153.
struct CandyRainScore: Equatable {
    static let rowBreakSeconds: Double = 0.9
    static let bonusPerEight = 5
    static let maxBonus = 40

    private(set) var score = 0
    private(set) var run = 0
    private(set) var eaten = 0
    private var lastCandyAt: Double?

    init() {}

    static func points(forRun run: Int, perCandy: Int) -> Int {
        return perCandy + min(maxBonus, (max(0, run) / 8) * bonusPerEight)
    }

    /// - Parameter time: seconds on any steady clock (scene time). Returns the points added.
    @discardableResult
    mutating func candyEaten(at time: Double, perCandy: Int = 10) -> Int {
        if let last = lastCandyAt, time - last > CandyRainScore.rowBreakSeconds {
            run = 0
        }
        lastCandyAt = time
        run += 1
        eaten += 1
        let points = CandyRainScore.points(forRun: run, perCandy: perCandy)
        score += points
        return points
    }
}

/// One Candy Rain run: the board, the waves and the score. The play field owns the engine state;
/// it asks `needsWave` after each tick and swaps in what `addWave` returns.
@MainActor
final class CandyRainModel: ObservableObject {
    /// Key in SaveData.bestScores.
    static let modeKey = "rain"
    /// The first wave sits at the bottom of a board this many rows high.
    static let startRows = 20
    static let columns = 12

    let seed: Int
    @Published private(set) var scoring = CandyRainScore()
    /// Index of the newest wave, 0 for the first.
    @Published private(set) var wave = 0
    private(set) var definition: LevelDefinition
    let startState: BoardState
    let firstTitle: String

    /// The next wave, made ahead of time by `prepareNext`.
    private var ready: (number: Int, wave: PictureGenerator.Wave)?
    private let pictures: [Picture]
    private let rules: FrogRules

    var score: Int { return scoring.score }
    /// Waves seen, for analytics and `LevelEnd.rainOver`.
    var waveCount: Int { return wave + 1 }
    var coins: Int { return FrogPayout.rainCoins(score: scoring.score, game: rules) }

    init(pictures: [Picture], seed: Int, rules: FrogRules = FrogRules()) {
        self.pictures = pictures
        self.seed = seed
        self.rules = rules
        let first = PictureGenerator.wave(pictures, seed: seed, number: 0)
        let board = CandyRainModel.firstBoard(first)
        definition = board
        startState = FrogEngine.start(board)
        firstTitle = first.title
    }

    /// `(Date.now / 1000 | 0) % 99991` in app.js.
    static func newSeed(now: Date = Date()) -> Int {
        return Int(now.timeIntervalSince1970.rounded(.down)) % 99_991
    }

    /// The first wave at the bottom of an empty 12 x 20 board, five pads.
    static func firstBoard(_ wave: PictureGenerator.Wave) -> LevelDefinition {
        var grid = wave.grid
        let empty = String(repeating: ".", count: columns)
        while grid.count < startRows { grid.insert(empty, at: 0) }
        let queues = wave.lines.map { line in line.map { $0.text }.joined(separator: " ") }
        return LevelDefinition(grid: grid, queues: queues, pads: 5)
    }

    /// Makes the next wave away from the main thread, so that the game does not stop when it is needed.
    /// The same seed and number always give the same wave, so it does not matter which way it was made.
    func prepareNext() {
        let number = wave + 1
        guard ready?.number != number else { return }
        let pictures = self.pictures, seed = self.seed
        Task { @MainActor [weak self] in
            let made = await Task.detached(priority: .utility) {
                PictureGenerator.wave(pictures, seed: seed, number: number)
            }.value
            guard let self = self, self.wave + 1 == number else { return }
            self.ready = (number, made)
        }
    }

    /// Fewer than 5 rows left: time for the next picture.
    func needsWave(_ state: BoardState) -> Bool {
        return state.eaten >= definition.total - definition.width * 5
    }

    /// Puts the next wave on top. Use the returned definition and state from now on.
    /// `current`: the board as the play field has it. Shuffle and Big Lick change it, so `definition` may be old.
    func addWave(_ state: BoardState, to current: LevelDefinition? = nil) -> (LevelDefinition, BoardState) {
        if let current = current { definition = current }
        wave += 1
        let next = ready?.number == wave ? ready!.wave : PictureGenerator.wave(pictures, seed: seed, number: wave)
        ready = nil
        let result = PictureGenerator.append(next, to: definition, state)
        definition = result.0
        return result
    }

    /// Call for every candy eaten. Returns the points added (for the floating number).
    @discardableResult
    func candyEaten(at time: Double) -> Int {
        return scoring.candyEaten(at: time, perCandy: rules.rainPointsPerCandy)
    }
}
