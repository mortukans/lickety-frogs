import XCTest

/// Engine parity with the prototype. Data: 04_LEVELS/test-vectors.json and levels.json, made by build_levels.js.
/// The engine files are compiled straight into the test target, so no app is started.
final class FrogEngineTests: XCTestCase {

    // MARK: File shapes

    private struct VectorFile: Decodable {
        let cases: [Case]
        let fullSolutions: [Full]
    }

    private struct LevelText: Decodable {
        let grid: [String]
        let queues: [String]
        let pads: Int?
        let snail: Int?
        let lock: Int?

        var definition: LevelDefinition {
            return LevelDefinition(grid: grid, queues: queues, pads: pads ?? 5, snail: snail ?? 0, lock: lock)
        }
    }

    private struct Move: Decodable {
        let type: String
        let queue: Int?
        let pad: Int?
    }

    private struct HopText: Decodable, Equatable {
        let queue: Int
        let pad: Int
    }

    /// [pad, column, "eat", left] or [column, row, "eat"].
    private struct Step: Decodable, Equatable {
        var numbers: [Int] = []
        var kind = ""

        init(numbers: [Int], kind: String) {
            self.numbers = numbers
            self.kind = kind
        }

        init(from decoder: Decoder) throws {
            var list = try decoder.unkeyedContainer()
            while !list.isAtEnd {
                if let number = try? list.decode(Int.self) {
                    numbers.append(number)
                } else {
                    kind = try list.decode(String.self)
                }
            }
        }
    }

    private struct Result: Decodable {
        let whyNot: Int?
        let hops: [HopText]?
        let ticks: [[Step]]?
        let eaten: [Step]?
    }

    private struct Dump: Decodable, Equatable {
        var cols: [String]
        var cracked: [Int]
        var pads: [String]
        var queues: [String]
        var sleep: [Int]
        var eaten: Int
        var sent: Int
        var gold: Int
        var snail: Int
        var locked: Int
    }

    private struct Case: Decodable {
        let name: String
        let level: LevelText
        let before: [Int]
        let stateBefore: Dump
        let move: Move
        let result: Result
        let stateAfter: Dump
        let status: String
    }

    private struct Full: Decodable {
        let level: Int
        let solution: String
        let trace: [[Int]]
        let end: String
    }

    private struct LevelFile: Decodable {
        let levels: [FrogLevel]
    }

    private func load<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
        let bundle = Bundle(for: FrogEngineTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "json"), "\(name).json is not in the test bundle")
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    private func dump(_ d: LevelDefinition, _ s: BoardState) -> Dump {
        let cols = d.cells.enumerated().map { x, column in
            String(column.dropFirst(s.gone[x]).map { $0.letter })
        }
        let pads: [String] = (0..<s.padCount).map { index in
            let pad = s.pads[index]
            if pad.isEmpty { return FrogEngine.isUsable(d, s, pad: index) ? "" : "snail" }
            return String(CandyColor.letters[pad.color]) + "\(pad.belly)"
        }
        let queues = d.lines.enumerated().map { line, frogs in
            frogs.dropFirst(s.head[line]).map { $0.text }.joined(separator: " ")
        }
        return Dump(cols: cols, cracked: s.cracked.indices.filter { s.cracked[$0] }, pads: pads, queues: queues,
                    sleep: s.sleep, eaten: s.eaten, sent: s.sent, gold: s.gold,
                    snail: s.hasSnail ? 1 : 0, locked: s.isLocked ? 1 : 0)
    }

    // MARK: Tests

    func testSingleMoves() throws {
        let file = try load("test-vectors", as: VectorFile.self)
        XCTAssertEqual(file.cases.count, 41)
        for item in file.cases {
            var d = item.level.definition
            var s = FrogEngine.start(d)
            FrogEngine.settle(d, &s)
            for line in item.before {
                XCTAssertNotNil(FrogEngine.tap(d, &s, line: line), item.name)
                FrogEngine.settle(d, &s)
            }
            XCTAssertEqual(dump(d, s), item.stateBefore, "before: \(item.name)")

            switch item.move.type {
            case "tap":
                let line = try XCTUnwrap(item.move.queue)
                let reason = FrogEngine.blocked(d, s, line)
                XCTAssertEqual(reason.rawValue, item.result.whyNot, "whyNot: \(item.name)")
                if reason == .none {
                    let hops = try XCTUnwrap(FrogEngine.tap(d, &s, line: line))
                    XCTAssertEqual(hops.map { HopText(queue: $0.line, pad: $0.pad) }, item.result.hops, item.name)
                    var ticks: [[Step]] = []
                    while true {
                        let licks = FrogEngine.tick(d, &s).licks
                        if licks.isEmpty { break }
                        if ticks.count < 6 {
                            ticks.append(licks.map { Step(numbers: [$0.pad, $0.column, $0.left], kind: $0.kind.rawValue) })
                        }
                    }
                    XCTAssertEqual(ticks, item.result.ticks, "ticks: \(item.name)")
                }
            case "bigLick":
                let made = try XCTUnwrap(FrogEngine.bigLick(d, s, pad: try XCTUnwrap(item.move.pad)))
                XCTAssertEqual(made.steps.map { Step(numbers: [$0.column, $0.row], kind: $0.kind.rawValue) },
                               item.result.eaten, item.name)
                d = made.definition
                s = made.state
                FrogEngine.settle(d, &s)
            case "addPad":
                s = try XCTUnwrap(FrogEngine.addPad(d, s))
                FrogEngine.settle(d, &s)
            default:
                XCTFail("unknown move \(item.move.type)")
            }
            XCTAssertEqual(dump(d, s), item.stateAfter, "after: \(item.name)")
            XCTAssertEqual(FrogEngine.status(d, s).rawValue, item.status, "status: \(item.name)")
        }
    }

    func testFullSolutionsStepByStep() throws {
        let file = try load("test-vectors", as: VectorFile.self)
        let levels = try load("levels", as: LevelFile.self).levels
        for full in file.fullSolutions {
            let d = levels[full.level - 1].definition
            var s = FrogEngine.start(d)
            FrogEngine.settle(d, &s)
            var trace: [[Int]] = []
            for line in full.solution.compactMap({ $0.wholeNumberValue }) {
                XCTAssertNotNil(FrogEngine.tap(d, &s, line: line), "level \(full.level)")
                let ticks = FrogEngine.settle(d, &s)
                trace.append([line, ticks, s.eaten, FrogEngine.frogsOnPads(s)])
            }
            XCTAssertEqual(trace, full.trace, "level \(full.level)")
            XCTAssertEqual(FrogEngine.status(d, s).rawValue, full.end, "level \(full.level)")
        }
    }

    func testAll300LevelsAreWonByTheirSolution() throws {
        let levels = try load("levels", as: LevelFile.self).levels
        XCTAssertEqual(levels.count, 300)
        for level in levels {
            let d = level.definition
            var s = FrogEngine.start(d)
            FrogEngine.settle(d, &s)
            for line in level.solution {
                XCTAssertNotNil(FrogEngine.tap(d, &s, line: line), "level \(level.id)")
                FrogEngine.settle(d, &s)
            }
            XCTAssertEqual(FrogEngine.status(d, s), .win, "level \(level.id)")
        }
    }

    func testBelliesMatchTheCandies() throws {
        for level in try load("levels", as: LevelFile.self).levels {
            var need = Array(repeating: 0, count: 12)
            for column in level.definition.cells {
                for candy in column where !candy.isFree { need[candy.colorIndex] += candy.isIced ? 2 : 1 }
            }
            for frog in level.definition.lines.flatMap({ $0 }) { need[frog.color] -= frog.belly }
            XCTAssertEqual(need, Array(repeating: 0, count: 12), "level \(level.id)")
        }
    }

    func testShuffleKeepsFrogsAndStaysSolvable() throws {
        let levels = try load("levels", as: LevelFile.self).levels
        for number in [12, 52, 101, 201] {
            let d = levels[number - 1].definition
            let made = try XCTUnwrap(FrogEngine.shuffle(d, FrogEngine.start(d), seed: 77))
            XCTAssertEqual(made.0.lines.flatMap { $0 }.map { $0.text }.sorted(), d.lines.flatMap { $0 }.map { $0.text }.sorted())
            XCTAssertEqual(made.0.lines.map { $0.count }, d.lines.map { $0.count })
            XCTAssertNotNil(FrogEngine.solve(made.0, made.1))
        }
    }

    func testSolverSpeed() throws {
        let levels = try load("levels", as: LevelFile.self).levels
        let d = levels[299].definition
        measure { _ = FrogEngine.solve(d, FrogEngine.start(d), maxNodes: 12_000) }
    }
}
