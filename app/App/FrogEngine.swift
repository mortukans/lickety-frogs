import Foundation

// Lickety Frogs rules engine. A line by line port of 03_PLAYABLE_PROTOTYPE/src/engine.js.
// Pure functions on value types: no UIKit, no SpriteKit, no clock. Random numbers only where a seed is passed in.
// If this file and engine.js ever disagree, engine.js is right. FrogEngineTests.swift checks both against test-vectors.json.

/// The twelve candy colours, in the order of `COLORS` in engine.js ("roygsbpknwca").
enum CandyColor: Int, CaseIterable, Hashable {
    case red, orange, yellow, green, sky, blue, purple, pink, brown, white, black, peach

    static let letters: [Character] = Array("roygsbpknwca")

    init?(letter: Character) {
        guard let index = CandyColor.letters.firstIndex(of: letter) else { return nil }
        self.init(rawValue: index)
    }

    var letter: Character { return CandyColor.letters[rawValue] }

    /// Part of the sprite names: candy_red, frog_red_idle.
    var assetName: String { return String(describing: self) }
}

/// One cell of the picture as a small number, the same codes as in engine.js:
/// colour 0...11, plus 16 when iced, 32 gold, 33 key.
struct Candy: Hashable {
    static let ice = 16
    static let gold = Candy(code: 32)
    static let key = Candy(code: 33)

    var code: Int

    var isFree: Bool { return code >= 32 }
    var isIced: Bool { return code < 32 && (code & Candy.ice) != 0 }
    /// 0...11. Only meaningful when `isFree` is false.
    var colorIndex: Int { return code & 15 }
    var color: CandyColor? { return isFree ? nil : CandyColor(rawValue: colorIndex) }

    var letter: Character {
        if self == Candy.gold { return "*" }
        if self == Candy.key { return "!" }
        let plain = CandyColor.letters[colorIndex]
        return isIced ? Character(String(plain).uppercased()) : plain
    }

    init(code: Int) { self.code = code }

    /// Nil for "." (an empty cell, only used above the first Candy Rain picture) and for unknown letters.
    init?(letter: Character) {
        if letter == "*" { self = Candy.gold; return }
        if letter == "!" { self = Candy.key; return }
        let lower = Character(String(letter).lowercased())
        guard let color = CandyColor(letter: lower) else { return nil }
        self.init(code: color.rawValue + (lower == letter ? 0 : Candy.ice))
    }
}

/// A frog in a line. Text form as in levels.json: "r12", "b8?", "g10z3", "k6&1".
struct Frog: Hashable {
    var color: Int
    var belly: Int
    var isMystery: Bool = false
    /// Other frogs that must hop before this one wakes up. 0 = awake.
    var sleep: Int = 0
    /// Frogs with the same number (not 0) are best friends.
    var pair: Int = 0

    init(color: Int, belly: Int, isMystery: Bool = false, sleep: Int = 0, pair: Int = 0) {
        self.color = color
        self.belly = belly
        self.isMystery = isMystery
        self.sleep = sleep
        self.pair = pair
    }

    init?(text: String) {
        let chars = Array(text)
        guard let first = chars.first, let color = CandyColor(letter: first) else { return nil }
        var index = 1

        func number() -> Int? {
            var value = 0
            var found = false
            while index < chars.count, let digit = chars[index].wholeNumberValue {
                value = value * 10 + digit
                found = true
                index += 1
            }
            return found ? value : nil
        }

        guard let belly = number() else { return nil }
        self.init(color: color.rawValue, belly: belly)
        if index < chars.count, chars[index] == "?" {
            isMystery = true
            index += 1
        }
        if index < chars.count, chars[index] == "z" {
            index += 1
            guard let value = number() else { return nil }
            sleep = value
        }
        if index < chars.count, chars[index] == "&" {
            index += 1
            guard let value = number() else { return nil }
            pair = value
        }
        guard index == chars.count else { return nil }
    }

    var text: String {
        var out = String(CandyColor.letters[color]) + String(belly)
        if isMystery { out += "?" }
        if sleep > 0 { out += "z\(sleep)" }
        if pair > 0 { out += "&\(pair)" }
        return out
    }
}

/// A place in a line: which line, how far from its start.
struct LinePlace: Hashable {
    var line: Int
    var index: Int
}

/// A level that is ready to play. Never changed by `tap` or `tick`. Boosters return a new one. DEF in engine.js.
struct LevelDefinition {
    let width: Int
    let height: Int
    /// cells[column] from the BOTTOM up.
    var cells: [[Candy]]
    let lines: [[Frog]]
    let pads: Int
    /// Candies that must be gone before the snail leaves the last pad. 0 = no snail.
    let snail: Int
    /// Line that is chained until the key is taken. -1 = none.
    let lock: Int
    let total: Int
    let pairs: [Int: [LinePlace]]

    init(width: Int, height: Int, cells: [[Candy]], lines: [[Frog]], pads: Int, snail: Int, lock: Int, total: Int) {
        self.width = width
        self.height = height
        self.cells = cells
        self.lines = lines
        self.pads = pads
        self.snail = snail
        self.lock = lock
        self.total = total
        var found: [Int: [LinePlace]] = [:]
        for (lineIndex, line) in lines.enumerated() {
            for (index, frog) in line.enumerated() where frog.pair > 0 {
                found[frog.pair, default: []].append(LinePlace(line: lineIndex, index: index))
            }
        }
        pairs = found
    }

    /// `compile` in engine.js. `grid` has the top row first.
    init(grid: [String], queues: [String], pads: Int = 5, snail: Int = 0, lock: Int? = nil) {
        let rows: [[Character]] = grid.map { Array($0) }
        let height = rows.count
        let width = rows.first?.count ?? 0
        var cells: [[Candy]] = []
        var total = 0
        for x in 0..<width {
            var column: [Candy] = []
            for y in stride(from: height - 1, through: 0, by: -1) {
                if let candy = Candy(letter: rows[y][x]) { column.append(candy) }
            }
            total += column.count
            cells.append(column)
        }
        let lines: [[Frog]] = queues.map { queue in
            queue.split(separator: " ").compactMap { Frog(text: String($0)) }
        }
        self.init(width: width, height: height, cells: cells, lines: lines, pads: pads, snail: snail,
                  lock: lock ?? -1, total: total)
    }
}

/// A lily pad. `color` is -1 when nobody sits on it.
struct Pad: Hashable {
    var color: Int = -1
    /// Licks left in the belly.
    var belly: Int = 0
    /// Column of the last lick, -1 before the first one.
    var lastColumn: Int = -1

    var isEmpty: Bool { return color < 0 }
}

/// Everything that changes during play. Copy it to try a move. STATE in engine.js.
struct BoardState: Hashable {
    var eaten = 0
    var sent = 0
    var padCount = 5
    var hasSnail = false
    var isLocked = false
    var gold = 0
    var taps = 0
    /// Candies already gone from the bottom of each column.
    var gone: [Int]
    /// True when the bottom candy of the column has had its ice cracked.
    var cracked: [Bool]
    /// Frogs that already left each line.
    var head: [Int]
    /// Hops until the front frog of each line wakes up.
    var sleep: [Int]
    var pads: [Pad]

    /// The search must not see two states as different only because of the number of taps.
    static func == (a: BoardState, b: BoardState) -> Bool {
        return a.eaten == b.eaten && a.sent == b.sent && a.padCount == b.padCount && a.hasSnail == b.hasSnail
            && a.isLocked == b.isLocked && a.gold == b.gold && a.gone == b.gone && a.cracked == b.cracked
            && a.head == b.head && a.sleep == b.sleep && a.pads == b.pads
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(eaten)
        hasher.combine(sent)
        hasher.combine(padCount)
        hasher.combine(gone)
        hasher.combine(cracked)
        hasher.combine(head)
        hasher.combine(sleep)
        hasher.combine(pads)
    }
}

/// Why a line cannot hop. The raw values are the numbers in test-vectors.json.
enum HopBlock: Int {
    case none = 0, emptyLine, lineLocked, asleep, partnerNotInFront, tooFewPads
}

struct Hop: Equatable {
    var line: Int
    var pad: Int
    var color: Int
    var belly: Int
}

enum LickKind: String {
    case eat, ice, gold, key
}

struct Lick: Equatable {
    /// -1 when a gold or key candy pops by itself.
    var pad: Int
    var column: Int
    var candy: Candy
    var kind: LickKind
    /// Belly left after the lick. 0 on `eat` or `ice` means: the frog is full and has already left the pad.
    var left: Int
}

struct TickResult {
    var licks: [Lick] = []
    var snailLeft = false
}

struct BigLickStep: Equatable {
    var column: Int
    /// Row counted from the bottom of the column before the booster.
    var row: Int
    var candy: Candy
    var kind: LickKind
}

enum BoardStatus: String {
    case win, play, lose
}

enum FrogEngine {
    static let maxPads = 8
    static let maxPadsInPlay = 7

    // MARK: Start and small questions

    static func start(_ d: LevelDefinition) -> BoardState {
        var s = BoardState(
            gone: Array(repeating: 0, count: d.width),
            cracked: Array(repeating: false, count: d.width),
            head: Array(repeating: 0, count: d.lines.count),
            sleep: d.lines.map { $0.first?.sleep ?? 0 },
            pads: Array(repeating: Pad(), count: maxPads)
        )
        s.padCount = d.pads
        s.hasSnail = d.snail > 0
        s.isLocked = d.lock >= 0
        wakeIfStuck(d, &s)
        return s
    }

    /// The candy that can be reached in this column.
    static func bottom(_ d: LevelDefinition, _ s: BoardState, _ x: Int) -> Candy? {
        let index = s.gone[x]
        return index < d.cells[x].count ? d.cells[x][index] : nil
    }

    static func front(_ d: LevelDefinition, _ s: BoardState, _ line: Int) -> Frog? {
        let index = s.head[line]
        return index < d.lines[line].count ? d.lines[line][index] : nil
    }

    static func isUsable(_ d: LevelDefinition, _ s: BoardState, pad: Int) -> Bool {
        return pad < s.padCount && !(s.hasSnail && pad == d.pads - 1)
    }

    static func freePads(_ d: LevelDefinition, _ s: BoardState) -> Int {
        return (0..<s.padCount).filter { isUsable(d, s, pad: $0) && s.pads[$0].isEmpty }.count
    }

    static func frogsOnPads(_ s: BoardState) -> Int {
        return (0..<s.padCount).filter { !s.pads[$0].isEmpty }.count
    }

    enum Partner: Equatable {
        case none, notInFront, line(Int)
    }

    static func partner(_ d: LevelDefinition, _ s: BoardState, _ line: Int) -> Partner {
        guard let frog = front(d, s, line), frog.pair > 0,
              let two = d.pairs[frog.pair], two.count >= 2 else { return .none }
        let other = two[0].line == line ? two[1] : two[0]
        return s.head[other.line] == other.index ? .line(other.line) : .notInFront
    }

    static func blocked(_ d: LevelDefinition, _ s: BoardState, _ line: Int) -> HopBlock {
        guard front(d, s, line) != nil else { return .emptyLine }
        if s.isLocked && line == d.lock { return .lineLocked }
        if s.sleep[line] > 0 { return .asleep }
        var needed = 1
        switch partner(d, s, line) {
        case .notInFront:
            return .partnerNotInFront
        case .line(let other):
            if s.isLocked && other == d.lock { return .lineLocked }
            if s.sleep[other] > 0 { return .asleep }
            needed = 2
        case .none:
            break
        }
        return freePads(d, s) >= needed ? .none : .tooFewPads
    }

    /// Sleepy frogs never end a game by themselves: if every front frog that is left sleeps, all of them wake up.
    @discardableResult
    static func wakeIfStuck(_ d: LevelDefinition, _ s: inout BoardState) -> Bool {
        var anyAsleep = false
        for line in d.lines.indices {
            switch blocked(d, s, line) {
            case .none, .tooFewPads: return false
            case .asleep: anyAsleep = true
            case .emptyLine, .lineLocked, .partnerNotInFront: break
            }
        }
        guard anyAsleep else { return false }
        for line in d.lines.indices { s.sleep[line] = 0 }
        return true
    }

    // MARK: Moves

    /// The front frog of the line (and its best friend) hops to the lowest free pads. Nil when it is blocked.
    static func tap(_ d: LevelDefinition, _ s: inout BoardState, line: Int) -> [Hop]? {
        guard blocked(d, s, line) == .none else { return nil }
        var movers = [line]
        if case .line(let other) = partner(d, s, line) {
            movers = [min(line, other), max(line, other)]
        }
        var hops: [Hop] = []
        for mover in movers {
            guard let frog = front(d, s, mover),
                  let pad = (0..<s.padCount).first(where: { isUsable(d, s, pad: $0) && s.pads[$0].isEmpty }) else { return nil }
            s.pads[pad] = Pad(color: frog.color, belly: frog.belly, lastColumn: -1)
            hops.append(Hop(line: mover, pad: pad, color: frog.color, belly: frog.belly))
        }
        // Sleepy fronts count the hop first, then the lines move up.
        for index in d.lines.indices where !movers.contains(index) && s.sleep[index] > 0 {
            s.sleep[index] = max(0, s.sleep[index] - movers.count)
        }
        for mover in movers {
            s.head[mover] += 1
            s.sleep[mover] = front(d, s, mover)?.sleep ?? 0
        }
        s.sent += movers.count
        s.taps += 1
        wakeIfStuck(d, &s)
        return hops
    }

    /// One lick for every frog that can lick, in pad order. A frog sweeps: it takes the next matching column to the right
    /// of its last lick and wraps round. No column is licked twice in one tick. Without a match it takes a gold or key candy.
    static func tick(_ d: LevelDefinition, _ s: inout BoardState) -> TickResult {
        var result = TickResult()
        var used = Array(repeating: false, count: d.width)
        for pad in 0..<s.padCount {
            let color = s.pads[pad].color
            if color < 0 { continue }
            let first = s.pads[pad].lastColumn + 1
            var hit = -1
            var free = -1
            for step in 0..<d.width {
                let x = (first + step) % d.width
                if used[x] { continue }
                guard let candy = bottom(d, s, x) else { continue }
                if candy.isFree {
                    if free < 0 { free = x }
                } else if candy.colorIndex == color {
                    hit = x
                    break
                }
            }
            if hit < 0 { hit = free }
            guard hit >= 0, let candy = bottom(d, s, hit) else { continue }
            used[hit] = true
            s.pads[pad].lastColumn = hit
            if candy.isFree {
                takeFree(candy, column: hit, &s)
                result.licks.append(Lick(pad: pad, column: hit, candy: candy, kind: candy == .gold ? .gold : .key,
                                         left: s.pads[pad].belly))
            } else {
                s.pads[pad].belly -= 1
                let left = s.pads[pad].belly
                if candy.isIced && !s.cracked[hit] {
                    s.cracked[hit] = true
                    result.licks.append(Lick(pad: pad, column: hit, candy: candy, kind: .ice, left: left))
                } else {
                    s.gone[hit] += 1
                    s.cracked[hit] = false
                    s.eaten += 1
                    result.licks.append(Lick(pad: pad, column: hit, candy: candy, kind: .eat, left: left))
                }
                if left == 0 { s.pads[pad] = Pad(color: -1, belly: 0, lastColumn: hit) }
            }
        }
        // Nobody is left outside the locked line: gold and key candies in the bottom row pop by themselves.
        if result.licks.isEmpty && openLinesAreEmpty(d, s) && frogsOnPads(s) == 0 {
            for x in 0..<d.width {
                guard let candy = bottom(d, s, x), candy.isFree else { continue }
                takeFree(candy, column: x, &s)
                result.licks.append(Lick(pad: -1, column: x, candy: candy, kind: candy == .gold ? .gold : .key, left: 0))
            }
        }
        if s.hasSnail && s.eaten >= d.snail {
            s.hasSnail = false
            result.snailLeft = true
        }
        if !result.licks.isEmpty { wakeIfStuck(d, &s) }
        return result
    }

    private static func takeFree(_ candy: Candy, column: Int, _ s: inout BoardState) {
        s.gone[column] += 1
        s.eaten += 1
        if candy == .gold { s.gold += 1 } else { s.isLocked = false }
    }

    private static func openLinesAreEmpty(_ d: LevelDefinition, _ s: BoardState) -> Bool {
        for line in d.lines.indices where front(d, s, line) != nil && !(s.isLocked && line == d.lock) { return false }
        return true
    }

    /// Ticks until nothing happens any more. Returns the number of ticks.
    @discardableResult
    static func settle(_ d: LevelDefinition, _ s: inout BoardState) -> Int {
        var ticks = 0
        while !tick(d, &s).licks.isEmpty { ticks += 1 }
        return ticks
    }

    static func isSettled(_ d: LevelDefinition, _ s: BoardState) -> Bool {
        var copy = s
        return tick(d, &copy).licks.isEmpty
    }

    /// Lines that can hop now. A pair is listed once, under its left line.
    static func moves(_ d: LevelDefinition, _ s: BoardState) -> [Int] {
        return d.lines.indices.filter { line in
            guard blocked(d, s, line) == .none else { return false }
            if case .line(let other) = partner(d, s, line) { return other > line }
            return true
        }
    }

    /// Ask only on a settled state.
    static func status(_ d: LevelDefinition, _ s: BoardState) -> BoardStatus {
        if s.eaten >= d.total { return .win }
        return moves(d, s).isEmpty ? .lose : .play
    }

    static func matchCount(_ d: LevelDefinition, _ s: BoardState, color: Int) -> Int {
        return (0..<d.width).filter { x in
            guard let candy = bottom(d, s, x) else { return false }
            return !candy.isFree && candy.colorIndex == color
        }.count
    }

    // MARK: Boosters

    /// Folds the progress into a fresh definition, so that cells and lines can be edited.
    static func rebase(_ d: LevelDefinition, _ s: BoardState, cells: [[Candy]]? = nil,
                       lines: [[Frog]]? = nil) -> (LevelDefinition, BoardState) {
        let newCells = cells ?? d.cells.enumerated().map { Array($0.element.dropFirst(s.gone[$0.offset])) }
        let newLines = lines ?? d.lines.enumerated().map { Array($0.element.dropFirst(s.head[$0.offset])) }
        let nd = LevelDefinition(width: d.width, height: d.height, cells: newCells, lines: newLines, pads: d.pads,
                                 snail: d.snail, lock: d.lock, total: d.total)
        var ns = s
        ns.gone = Array(repeating: 0, count: d.width)
        ns.head = Array(repeating: 0, count: d.lines.count)
        return (nd, ns)
    }

    static func addPad(_ d: LevelDefinition, _ s: BoardState) -> BoardState? {
        guard s.padCount < maxPadsInPlay else { return nil }
        var ns = s
        ns.padCount += 1
        wakeIfStuck(d, &ns)
        return ns
    }

    /// Big Lick: the frog on this pad reaches ANY candy of its colour, lowest rows first, left to right, until it is full.
    static func bigLick(_ d: LevelDefinition, _ s: BoardState,
                        pad: Int) -> (definition: LevelDefinition, state: BoardState, steps: [BigLickStep])? {
        guard s.pads.indices.contains(pad), !s.pads[pad].isEmpty else { return nil }
        var (nd, ns) = rebase(d, s)
        let color = ns.pads[pad].color
        var steps: [BigLickStep] = []
        var removed: [Set<Int>] = Array(repeating: [], count: nd.width)
        let top = nd.cells.map { $0.count }.max() ?? 0
        rows: for row in 0..<top {
            if ns.pads[pad].belly <= 0 { break rows }
            for x in 0..<nd.width {
                if ns.pads[pad].belly <= 0 { break rows }
                guard row < nd.cells[x].count else { continue }
                let candy = nd.cells[x][row]
                if candy.isFree || candy.colorIndex != color { continue }
                if candy.isIced && !(row == 0 && ns.cracked[x]) {
                    ns.pads[pad].belly -= 1
                    steps.append(BigLickStep(column: x, row: row, candy: candy, kind: .ice))
                    if ns.pads[pad].belly == 0 {
                        nd.cells[x][row] = Candy(code: candy.colorIndex)
                        break rows
                    }
                }
                ns.pads[pad].belly -= 1
                removed[x].insert(row)
                ns.eaten += 1
                steps.append(BigLickStep(column: x, row: row, candy: candy, kind: .eat))
            }
        }
        for x in 0..<nd.width {
            if removed[x].contains(0) { ns.cracked[x] = false }
            nd.cells[x] = nd.cells[x].enumerated().filter { !removed[x].contains($0.offset) }.map { $0.element }
        }
        if ns.pads[pad].belly <= 0 { ns.pads[pad].color = -1 }
        if ns.hasSnail && ns.eaten >= nd.snail { ns.hasSnail = false }
        wakeIfStuck(nd, &ns)
        return (nd, ns, steps)
    }

    /// Shuffle: plain frogs swap places. Best friends and sleepy frogs keep theirs.
    /// The first order of at most 60 that the solver can finish is used, otherwise the first order.
    static func shuffle(_ d: LevelDefinition, _ s: BoardState, seed: UInt32) -> (LevelDefinition, BoardState)? {
        var random = SeededRandom(seed: seed)
        var first: (LevelDefinition, BoardState)?
        for _ in 0..<60 {
            let (rd, rs) = rebase(d, s)
            var slots: [LinePlace] = []
            var bag: [Frog] = []
            for (line, frogs) in rd.lines.enumerated() {
                for (index, frog) in frogs.enumerated() where frog.pair == 0 && frog.sleep == 0 {
                    slots.append(LinePlace(line: line, index: index))
                    bag.append(frog)
                }
            }
            if bag.count < 2 { return nil }
            random.shuffle(&bag)
            var lines = rd.lines
            for (index, slot) in slots.enumerated() { lines[slot.line][slot.index] = bag[index] }
            let (nd, rebased) = rebase(rd, rs, lines: lines)
            var ns = rebased
            wakeIfStuck(nd, &ns)
            if first == nil { first = (nd, ns) }
            if solve(nd, ns, maxNodes: 1_500) != nil { return (nd, ns) }
        }
        return first
    }

    // MARK: Solver

    /// Depth first over settled states, best looking move first, with a set of seen states.
    /// Returns the lines to tap, or nil when nothing was found within `maxNodes`. Run it off the main thread.
    static func solve(_ d: LevelDefinition, _ start: BoardState, maxNodes: Int = 40_000) -> [Int]? {
        var seen: Set<BoardState> = []
        var nodes = 0
        var path: [Int] = []

        func search(_ s: BoardState) -> Bool {
            if s.eaten >= d.total { return true }
            guard seen.insert(s).inserted else { return false }
            nodes += 1
            if nodes > maxNodes { return false }
            var next: [(line: Int, state: BoardState, value: Int, order: Int)] = []
            for (order, line) in moves(d, s).enumerated() {
                var t = s
                _ = tap(d, &t, line: line)
                settle(d, &t)
                next.append((line, t, freePads(d, t) * 1_000 + t.eaten - s.eaten, order))
            }
            // JavaScript's sort keeps equal items in order, Swift's does not promise it.
            next.sort { $0.value != $1.value ? $0.value > $1.value : $0.order < $1.order }
            for option in next {
                path.append(option.line)
                if search(option.state) { return true }
                path.removeLast()
                if nodes > maxNodes { return false }
            }
            return false
        }

        var s = start
        settle(d, &s)
        return search(s) ? path : nil
    }
}
