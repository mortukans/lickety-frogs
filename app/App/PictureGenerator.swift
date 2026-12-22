import Foundation

// Makes the Daily Picture and the waves of Candy Rain on the phone. A port of 03_PLAYABLE_PROTOTYPE/src/gen.js.
// The 300 journey levels are NOT made here: they are ready in levels.json.
// The order of the random calls matters. Do not "tidy up" this file, or phones will show different puzzles.
// FrogGeneratorTests.swift checks 7 days and 5 waves against generator-vectors.json.

struct Picture {
    let id: String
    let title: String
    let backgrounds: [String]
    let rows: [[Character]]

    var width: Int { return rows.first?.count ?? 0 }
    var height: Int { return rows.count }

    /// Reads pictures.txt. Mode F: full rows. E: left half, mirrored. O: left half with the middle column, mirrored.
    static func parse(_ text: String) -> [Picture] {
        var result: [Picture] = []
        var header: [String] = []
        var rows: [[Character]] = []

        func finish() {
            guard header.count >= 4 else { return }
            result.append(Picture(id: header[0], title: header[1],
                                  backgrounds: header[3].split(separator: ",").map(String.init), rows: rows))
        }

        for line in text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init) {
            if line.hasPrefix("#") { continue }
            if line.hasPrefix("@") {
                finish()
                header = line.dropFirst().split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                rows = []
                continue
            }
            let left = Array(line)
            let right = Array(left.reversed())
            switch header.count > 2 ? header[2] : "F" {
            case "E": rows.append(left + right)
            case "O": rows.append(left + right.dropFirst())
            default: rows.append(left)
            }
        }
        finish()
        return result
    }
}

/// A made level, ready for `LevelDefinition`.
struct GeneratedLevel {
    var title: String
    var pictureID: String
    var grid: [String]
    var queues: [String]
    var snail: Int?
    var lock: Int?
    /// One way to win, as line numbers.
    var solution: [Int]

    var definition: LevelDefinition {
        return LevelDefinition(grid: grid, queues: queues, pads: 5, snail: snail ?? 0, lock: lock)
    }
}

struct TwistAmounts {
    var gold = 0
    var ice = 0
    var mystery = 0
    var pair = 0
    var sleepy = 0
    var snail = 0
    var key = 0
}

enum PictureGenerator {

    // MARK: Tables

    /// Second colour that decorates a background: clouds, stars, dots.
    private static let decoration: [Character: Character] = [
        "s": "w", "b": "y", "w": "s", "y": "o", "k": "w", "g": "y", "p": "k", "o": "y", "c": "w", "r": "o", "a": "w", "n": "o"
    ]

    /// Colour swaps that keep a picture readable. "ry": red becomes yellow. The order inside each list matters.
    private static let swaps: [String: [String]] = [
        "heart": ["rk", "rp", "rb", "ro"], "cherry": ["rp", "ro", "rk"], "star": ["yk", "yo", "yg"],
        "mushroom": ["rp", "ro", "rb", "rk"], "apple": ["rg", "ry"], "fish": ["or", "op", "ok", "oy"],
        "duck": ["yk", "yw", "yg"], "butterfly": ["pb", "pr", "ps"], "teapot": ["br", "bp", "bg", "bk"],
        "whale": ["bp", "bk", "bc"], "rocket": ["ro", "rp", "rg"], "donut": ["kn", "kg", "kr", "kp"],
        "umbrella": ["rp", "rb", "rg", "rk"], "cat": ["oa", "os", "ok"], "lighthouse": ["rb", "ro", "rp"],
        "icecream": ["kg", "ky", "ks", "kp"], "cupcake": ["kp", "ks", "ky", "kr"],
        "snail": ["op", "ob", "or", "ok"], "ladybug": ["ro", "ry", "rp"], "crab": ["ro", "rp", "rb"],
        "octopus": ["pg", "py", "pa", "pn"], "turtle": ["gs", "gp", "gb"], "owl": ["np", "nb", "no"],
        "fox": ["oa", "or", "on"], "bear": ["no", "np", "nb"], "rabbit": ["wa", "wn", "ws"],
        "pig": ["ks", "ky", "kp"], "chick": ["yk", "yo", "ys"], "frogface": ["gr", "gp", "go", "gk"],
        "balloon": ["rb", "rp", "rk", "rg"], "sailboat": ["rp", "ro", "rk", "rg"], "gem": ["br", "bg", "bp", "bk"],
        "gift": ["rb", "rg", "rk", "rp"], "guitar": ["or", "ob", "op"], "candle": ["wk", "wr", "ws"],
        "house": ["rb", "rp", "rg"], "tulip": ["rp", "ro", "ry", "rk"], "grapes": ["pg", "pr", "pb"],
        "coffee": ["rb", "rp", "rg", "ro"], "candy": ["pr", "pb", "pg", "po"], "robot": ["so", "sk", "sg"],
        "ufo": ["pr", "po", "pk"], "planet": ["op", "or", "ok", "og"], "volcano": ["np", "nb", "nc"],
        "camera": ["br", "bp", "bk", "bg"], "car": ["rb", "rp", "rg", "ro"], "flamingo": ["kr", "ko", "kp"],
        "parrot": ["rg", "rp", "ro"], "seahorse": ["op", "or", "ok"], "starfish": ["or", "op", "ob"],
        "jellyfish": ["ks", "ky", "kg"], "pumpkin": ["ow", "og"], "acorn": ["nr", "ng"],
        "letter": ["wk", "wy", "ws"], "boot": ["yr", "yg", "yk", "yb"], "headphones": ["pr", "pb", "pg"],
        "dragonfly": ["bp", "br", "bo"], "lantern": ["rg", "rp", "rk"], "icepop": ["rk", "rp", "rg"],
        "cloud": ["ws", "wk"], "tree": ["gk", "go", "gy"], "crown": ["yw", "yo"], "bell": ["yw", "yo"]
    ]

    // MARK: Picture to grid

    private struct Look {
        var isMirrored = false
        var swap: [Character] = []
        var background: String
        var hasDecoration = false
        /// Purple frame with yellow corners, the only frame that the daily picture uses.
        var hasCorners = false
        var left = 0
        var right = 0
        var top = 0
        var bottom = 0
        var seed: UInt32
    }

    private static func compose(_ picture: Picture, _ look: Look) -> [[Character]] {
        let frame = look.hasCorners ? 1 : 0
        let left = look.left + frame
        let top = look.top + frame
        let width = picture.width + left + look.right + frame
        let height = picture.height + top + look.bottom + frame
        let parts = look.background.split(separator: "_").map(String.init)
        let sky = Character(parts[0])
        let ground: Character? = parts.count > 1 ? Character(parts[1]) : nil
        let groundHeight = ground == nil ? 0 : max(1, look.bottom + 1) + frame
        let skyHeight = height - groundHeight

        var grid = Array(repeating: Array(repeating: sky, count: width), count: height)
        var mask = Array(repeating: Array(repeating: false, count: width), count: height)
        if let ground = ground {
            for y in skyHeight..<height {
                for x in 0..<width { grid[y][x] = ground }
            }
        }
        for y in 0..<picture.height {
            for x in 0..<picture.width {
                var letter = picture.rows[y][look.isMirrored ? picture.width - 1 - x : x]
                if letter == "." { continue }
                if look.swap.count == 2 && letter == look.swap[0] { letter = look.swap[1] }
                grid[y + top][x + left] = letter
                mask[y + top][x + left] = true
            }
        }

        if look.hasDecoration {
            let second = decoration[sky] ?? "w"
            var random = SeededRandom(seed: look.seed == 0 ? 1 : look.seed)
            let clouds: [[String]] = [[".##.", "####"], [".#.", "###"], ["##"]]
            let dots: [[String]] = [[".#.", "###", ".#."], ["#"], ["#"]]
            let shapes = (sky == "s" || sky == "k" || sky == "o") ? clouds : dots

            func isClear(_ x0: Int, _ y0: Int, _ w: Int, _ h: Int) -> Bool {
                for y in (y0 - 1)...(y0 + h) {
                    for x in (x0 - 1)...(x0 + w) where y >= 0 && y < height && x >= 0 && x < width {
                        if mask[y][x] { return false }
                    }
                }
                return x0 >= frame && y0 >= frame && x0 + w <= width - frame && y0 + h <= skyHeight - frame
            }

            for i in 0..<40 {
                let x0 = random.nextInt(width)
                let y0 = random.nextInt(skyHeight)
                let shape: [[Character]] = shapes[i < 14 ? 0 : (i < 26 ? 1 : 2)].map { Array($0) }
                if !isClear(x0, y0, shape[0].count, shape.count) { continue }
                for (dy, row) in shape.enumerated() {
                    for (dx, mark) in row.enumerated() where mark == "#" {
                        grid[y0 + dy][x0 + dx] = second
                        mask[y0 + dy][x0 + dx] = true
                    }
                }
            }
        }

        if look.hasCorners {
            for y in 0..<height {
                for x in 0..<width where x == 0 || y == 0 || x == width - 1 || y == height - 1 {
                    let isCorner = (x < 2 || x > width - 3) && (y < 2 || y > height - 3)
                    grid[y][x] = isCorner ? "y" : "p"
                }
            }
        }
        return grid
    }

    private static func strings(_ grid: [[Character]]) -> [String] {
        return grid.map { String($0) }
    }

    // MARK: Frogs

    private static func licks(_ grid: [[Character]]) -> [Character: Int] {
        var result: [Character: Int] = [:]
        for row in grid {
            for letter in row {
                guard let candy = Candy(letter: letter), let color = candy.color else { continue }
                result[color.letter, default: 0] += candy.isIced ? 2 : 1
            }
        }
        return result
    }

    /// Splits the licks of every colour into bellies of about `average`.
    private static func bellies(_ grid: [[Character]], average: Double, _ random: inout SeededRandom) -> [Frog] {
        let need = licks(grid)
        var result: [Frog] = []
        for letter in need.keys.sorted(by: { String($0) < String($1) }) {
            guard let color = CandyColor(letter: letter), let total = need[letter] else { continue }
            var count = max(1, roundHalfUp(Double(total) / average))
            if Double(total) / Double(count) > 40 { count = Int((Double(total) / 40).rounded(.up)) }
            var parts = Array(repeating: total / count, count: count)
            for i in 0..<(total - (total / count) * count) { parts[i] += 1 }
            var i = 0
            while i + 1 < count {
                let shift = Int((random.nextDouble() * Double(parts[i]) * 0.45).rounded(.down))
                parts[i] += shift
                parts[i + 1] -= shift
                if parts[i] > 40 || parts[i + 1] < 2 {
                    parts[i] -= shift
                    parts[i + 1] += shift
                }
                i += 2
            }
            for part in parts { result.append(Frog(color: color.rawValue, belly: part)) }
        }
        return result
    }

    /// Math.round of JavaScript for positive numbers.
    private static func roundHalfUp(_ value: Double) -> Int {
        return Int((value + 0.5).rounded(.down))
    }

    private static func seat(_ frog: Frog, _ d: LevelDefinition, _ s: inout BoardState) {
        guard let pad = (0..<s.padCount).first(where: {
            FrogEngine.isUsable(d, s, pad: $0) && s.pads[$0].isEmpty
        }) else { return }
        s.pads[pad] = Pad(color: frog.color, belly: frog.belly, lastColumn: -1)
    }

    /// Plays the level forward with a free choice of frogs. The order in which they are sent becomes the order in the lines,
    /// so one solution exists by construction. noise 0: always a frog that can eat now. noise 1: any frog.
    private static func buildLines(_ grid: [[Character]], frogs: [Frog], lineCount: Int, noise: Double,
                                   _ random: inout SeededRandom, pads: Int) -> [[Frog]]? {
        let d = LevelDefinition(grid: strings(grid), queues: [""], pads: pads)
        for _ in 0..<12 {
            var rest = frogs
            var order: [Frog] = []
            var s = FrogEngine.start(d)
            var worked = true
            FrogEngine.settle(d, &s)
            while !rest.isEmpty {
                if FrogEngine.freePads(d, s) < 1 { worked = false; break }
                let isTight = FrogEngine.freePads(d, s) < 2
                let good = rest.indices.filter { FrogEngine.matchCount(d, s, color: rest[$0].color) > 0 }
                var pick: Int
                if !good.isEmpty && (isTight || random.nextDouble() > noise) {
                    pick = good[random.nextInt(good.count)]
                } else {
                    pick = random.nextInt(rest.count)
                }
                if isTight && !good.isEmpty {
                    var best = -1
                    for candidate in good {
                        var t = s
                        seat(rest[candidate], d, &t)
                        FrogEngine.settle(d, &t)
                        let value = FrogEngine.freePads(d, t) * 1_000 + t.eaten
                        if value > best {
                            best = value
                            pick = candidate
                        }
                    }
                }
                let frog = rest.remove(at: pick)
                order.append(frog)
                seat(frog, d, &s)
                FrogEngine.settle(d, &s)
            }
            if !worked || s.eaten < d.total { continue }
            var lines: [[Frog]] = Array(repeating: [], count: lineCount)
            for (i, frog) in order.enumerated() {
                let shortest = lines.map { $0.count }.min() ?? 0
                let limit = shortest + (i < lineCount ? 0 : 1)
                let options = lines.indices.filter { lines[$0].count <= limit }
                lines[options[random.nextInt(options.count)]].append(frog)
            }
            return lines
        }
        return nil
    }

    // MARK: Twists

    private static func twist(_ source: [[Character]], _ amounts: TwistAmounts, _ random: inout SeededRandom,
                              background: [Character]) -> [[Character]] {
        var grid = source
        let height = grid.count
        let width = grid[0].count

        func findBackground(_ random: inout SeededRandom, from: Int, to: Int) -> (x: Int, y: Int)? {
            for _ in 0..<400 {
                let x = random.nextInt(width)
                let y = from + Int((random.nextDouble() * Double(to - from)).rounded(.down))
                if background.contains(grid[y][x]) { return (x, y) }
            }
            return nil
        }

        for _ in 0..<amounts.gold {
            if let place = findBackground(&random, from: 0, to: height - 1) { grid[place.y][place.x] = "*" }
        }
        if amounts.key > 0 {
            let from = Int((Double(height) * 0.35).rounded(.down))
            let to = Int((Double(height) * 0.75).rounded(.down))
            if let place = findBackground(&random, from: from, to: to) { grid[place.y][place.x] = "!" }
        }
        if amounts.ice > 0 {
            var done = 0
            var tries = 0
            while tries < 200 && done < amounts.ice {
                tries += 1
                let w = 2 + random.nextInt(3)
                let h = 1 + random.nextInt(2)
                let x = random.nextInt(width - w)
                let y = Int((Double(height) * 0.25 + random.nextDouble() * (Double(height) * 0.75 - Double(h))).rounded(.down))
                for yy in y..<(y + h) {
                    for xx in x..<(x + w) where done < amounts.ice {
                        guard let candy = Candy(letter: grid[yy][xx]), !candy.isFree, !candy.isIced else { continue }
                        grid[yy][xx] = Candy(code: candy.code + Candy.ice).letter
                        done += 1
                    }
                }
            }
        }
        return grid
    }

    private static func twistFrogs(_ lines: inout [[Frog]], _ amounts: TwistAmounts, _ random: inout SeededRandom) {
        if amounts.pair > 0 {
            for number in 1...amounts.pair {
                for _ in 0..<60 {
                    let line = random.nextInt(lines.count - 1)
                    let index = 1 + random.nextInt(3)
                    let other = max(0, index + random.nextInt(3) - 1)
                    guard index < lines[line].count, other < lines[line + 1].count else { continue }
                    let a = lines[line][index]
                    let b = lines[line + 1][other]
                    if a.pair == 0 && b.pair == 0 && a.sleep == 0 && b.sleep == 0 && a.color != b.color {
                        lines[line][index].pair = number
                        lines[line + 1][other].pair = number
                        break
                    }
                }
            }
        }
        for _ in 0..<amounts.sleepy {
            for _ in 0..<60 {
                let line = random.nextInt(lines.count)
                let index = random.nextInt(max(1, lines[line].count - 1))
                guard index < lines[line].count else { continue }
                if lines[line][index].pair == 0 && lines[line][index].sleep == 0 {
                    lines[line][index].sleep = 2 + random.nextInt(3)
                    break
                }
            }
        }
        if amounts.mystery > 0 {
            var places: [LinePlace] = []
            for (line, frogs) in lines.enumerated() {
                for (index, frog) in frogs.enumerated() where index > 0 && frog.pair == 0 && frog.sleep == 0 {
                    places.append(LinePlace(line: line, index: index))
                }
            }
            for _ in 0..<amounts.mystery where !places.isEmpty {
                let place = places.remove(at: random.nextInt(places.count))
                lines[place.line][place.index].isMystery = true
            }
        }
    }

    // MARK: Difficulty

    /// Plays one whole game. careful: sends the front frog that can eat most right now. Returns true for a win.
    private static func playOut(_ d: LevelDefinition, _ random: inout SeededRandom, careful: Bool) -> Bool {
        var s = FrogEngine.start(d)
        while true {
            FrogEngine.settle(d, &s)
            if s.eaten >= d.total { return true }
            let moves = FrogEngine.moves(d, s)
            if moves.isEmpty { return false }
            var line = moves[random.nextInt(moves.count)]
            if careful {
                var best = -1.0
                for move in moves {
                    guard let frog = FrogEngine.front(d, s, move) else { continue }
                    var value = 0.0
                    if !frog.isMystery {
                        value = Double(min(frog.belly, FrogEngine.matchCount(d, s, color: frog.color)))
                            + random.nextDouble() * 1.5
                    }
                    if value > best {
                        best = value
                        line = move
                    }
                }
            }
            _ = FrogEngine.tap(d, &s, line: line)
        }
    }

    /// 0 to 100: share of lost games of two simple players.
    private static func difficulty(_ d: LevelDefinition, plays: Int, seed: UInt32) -> Double {
        var random = SeededRandom(seed: seed == 0 ? 7 : seed)
        var randomLost = 0
        var casualLost = 0
        for _ in 0..<plays {
            if !playOut(d, &random, careful: false) { randomLost += 1 }
            if !playOut(d, &random, careful: true) { casualLost += 1 }
        }
        let count = Double(plays)
        return 100 * (0.35 * (Double(randomLost) / count) + 0.65 * (Double(casualLost) / count))
    }

    private static func makeLevel(_ source: [[Character]], background: [Character], lineCount: Int, average: Double,
                                  twists: TwistAmounts, target: Double, tries: Int, seed: UInt32,
                                  plays: Int) -> GeneratedLevel? {
        var random = SeededRandom(seed: seed)
        let grid = twist(source, twists, &random, background: background)
        var best: (error: Double, level: GeneratedLevel)?
        for attempt in 0..<tries {
            let noise = target < 6 ? 0 : min(1, 0.15 + random.nextDouble() * 0.85 * min(1, 0.3 + target / 60))
            let frogs = bellies(grid, average: average * (0.85 + random.nextDouble() * 0.3), &random)
            guard var lines = buildLines(grid, frogs: frogs, lineCount: lineCount, noise: noise, &random,
                                         pads: 5 - (twists.snail > 0 ? 1 : 0)) else { continue }
            twistFrogs(&lines, twists, &random)
            var level = GeneratedLevel(title: "", pictureID: "", grid: strings(grid),
                                       queues: lines.map { $0.map { $0.text }.joined(separator: " ") },
                                       snail: nil, lock: nil, solution: [])
            if twists.snail > 0 {
                let cells = Double(grid.count * grid[0].count)
                level.snail = roundHalfUp(cells * (0.25 + random.nextDouble() * 0.2))
            }
            if twists.key > 0 && grid.contains(where: { $0.contains("!") }) {
                level.lock = random.nextInt(lineCount)
            }
            let d = level.definition
            guard let solution = FrogEngine.solve(d, FrogEngine.start(d), maxNodes: 2_500) else { continue }
            let error = abs(difficulty(d, plays: plays, seed: seed &+ UInt32(attempt)) - target)
            if error < (best?.error ?? Double.infinity) {
                level.solution = solution
                best = (error, level)
                if error < 2.5 { break }
            }
        }
        return best?.level
    }

    // MARK: Daily Picture and Candy Rain

    /// Days since 1 January 1970 in the player's own time zone. The number that the prototype calls `today()`.
    static func dayNumber(for date: Date = Date(), timeZone: TimeZone = .current) -> Int {
        let local = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        return Int((local / 86_400).rounded(.down))
    }

    /// The same puzzle for everyone on this day. Takes up to a second, so run it in a background task and keep the result.
    static func daily(_ pictures: [Picture], day: Int) -> GeneratedLevel {
        var random = SeededRandom(seed: UInt32(truncatingIfNeeded: day * 7_919 + 13))
        let picture = pictures[random.nextInt(pictures.count)]
        let options = swaps[picture.id] ?? []
        let background = picture.backgrounds[random.nextInt(picture.backgrounds.count)]
        let side = max(1, (17 - picture.width) / 2)
        var look = Look(background: background, seed: UInt32(truncatingIfNeeded: day))
        look.isMirrored = random.nextDouble() < 0.5
        if random.nextDouble() < 0.4 && !options.isEmpty {
            look.swap = Array(options[random.nextInt(options.count)])
        }
        look.hasDecoration = true
        look.hasCorners = random.nextDouble() < 0.5
        look.left = side
        look.right = side
        look.top = 2
        look.bottom = 1
        if look.swap.count == 2 && look.swap[1] == background.first { look.swap = [] }

        let grid = compose(picture, look)
        let week: [TwistAmounts] = [
            TwistAmounts(gold: 3), TwistAmounts(gold: 2, ice: 10), TwistAmounts(gold: 2, mystery: 5),
            TwistAmounts(gold: 2, pair: 2), TwistAmounts(gold: 2, sleepy: 2), TwistAmounts(gold: 2, snail: 1),
            TwistAmounts(gold: 3, key: 1)
        ]
        var round = 0
        while true {
            let twists = round > 3 ? TwistAmounts(gold: 2) : week[day % 7]
            let made = makeLevel(grid, background: background.filter { $0 != "_" }.map { $0 }, lineCount: 4 + day % 2,
                                 average: 15, twists: twists, target: 30, tries: 10,
                                 seed: UInt32(truncatingIfNeeded: day * 31 + 7 + round), plays: 10)
            if var level = made {
                level.title = picture.title
                level.pictureID = picture.id
                return level
            }
            round += 1
        }
    }

    struct Wave {
        var title: String
        var pictureID: String
        var grid: [String]
        var lines: [[Frog]]
    }

    /// One Candy Rain wave: a picture 12 columns wide and the frogs for its 4 lines.
    static func wave(_ pictures: [Picture], seed: Int, number: Int) -> Wave {
        var random = SeededRandom(seed: UInt32(truncatingIfNeeded: seed + number * 101))
        let fitting = pictures.filter { $0.width <= 11 && $0.height <= 13 }
        let picture = fitting[random.nextInt(fitting.count)]
        let left = (12 - picture.width) / 2
        let background = picture.backgrounds[random.nextInt(picture.backgrounds.count)]
        var look = Look(background: background, seed: UInt32(truncatingIfNeeded: seed + number))
        look.left = left
        look.right = 12 - picture.width - left
        look.top = 1
        let grid = compose(picture, look)
        while true {
            let frogs = bellies(grid, average: Double(11 + min(6, number)), &random)
            if let lines = buildLines(grid, frogs: frogs, lineCount: 4, noise: min(0.75, 0.12 * Double(number)),
                                      &random, pads: number < 3 ? 5 : 4) {
                return Wave(title: picture.title, pictureID: picture.id, grid: strings(grid), lines: lines)
            }
        }
    }

    /// Puts the next wave on top of the picture and behind the waiting frogs. `addWave` in play.js.
    static func append(_ wave: Wave, to d: LevelDefinition, _ s: BoardState) -> (LevelDefinition, BoardState) {
        let (base, state) = FrogEngine.rebase(d, s)
        let extra = LevelDefinition(grid: wave.grid, queues: [""])
        var cells = base.cells
        for x in cells.indices { cells[x] += extra.cells[x] }
        var lines = base.lines
        for index in lines.indices { lines[index] += wave.lines[index] }
        let nd = LevelDefinition(width: base.width, height: base.height, cells: cells, lines: lines, pads: base.pads,
                                 snail: 0, lock: -1, total: d.total + extra.total)
        return (nd, state)
    }
}
