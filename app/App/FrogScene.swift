import SpriteKit
import UIKit

/// What the scene tells the board around it. The scene knows nothing about coins, ads, sound files or texts on screen.
@MainActor
protocol FrogSceneHost: AnyObject {
    func scenePlay(_ sound: PlaySound, volume: Float)
    func sceneHaptic(_ kind: PlayHaptic)
    func sceneToast(_ key: String, n: Int?)
    func sceneDidMove(line: Int)
    func sceneProgress(_ share: Double)
    func sceneSelecting(_ isOn: Bool)
    func sceneBigLickDone()
    func sceneLayoutChanged()
    func sceneDidWin(_ stats: PlayStats)
    func sceneDidFail(_ stats: PlayStats, share: Double, left: Int)
    /// Candy Rain: fewer than 5 rows of candy are left.
    func sceneNeedsWave()
    /// A gold candy was eaten here (scene points from the top left).
    func sceneGoldEaten(at point: CGPoint)
    /// A frog's tongue is home after `count` candies (VoiceOver).
    func sceneFrogAte(color: Int, count: Int, freePads: Int)
}

struct PlayStats {
    var boosters = 0
    var revives = 0
    var gold = 0
    var taps = 0
    /// Most frogs on pads at the same time.
    var peakPads = 0
    var eaten = 0
    var score = 0
}

/// One lick on its way: tongue out at `t0`, candy reached at `t1` (play.js `licks`).
private struct LickView {
    var id: Int
    var frog: FrogView?
    var cell: CandyCell
    var column: Int
    var kind: LickKind
    var code: Int
    var t0: CGFloat
    var t1: CGFloat
    var left: Int
    var pad: Int
    var isBig: Bool
    var isDone = false
}

private func clamp(_ v: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { return v < a ? a : (v > b ? b : v) }
private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { return a + (b - a) * t }
private func easeOut(_ t: CGFloat) -> CGFloat { return 1 - pow(1 - t, 3) }
private func easeIn(_ t: CGFloat) -> CGFloat { return t * t * t }
private func easeInOut(_ t: CGFloat) -> CGFloat { return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }
private func easeBack(_ t: CGFloat) -> CGFloat {
    let c: CGFloat = 1.9
    return 1 + (c + 1) * pow(t - 1, 3) + c * pow(t - 1, 2)
}

/// The play field. A port of play.js: the same clock, the same tick order, the same springs.
///
/// The rule to keep: the engine runs AHEAD. `state` is always the truth, taps change it at once, the nodes only show
/// what already happened. No animation callback changes `state`. The only trick on the engine is the one of play.js:
/// while a frog is still in the air, its pad is hidden from the tick, so that frog alone waits; the others go on licking.
@MainActor
final class FrogScene: SKScene {
    weak var host: FrogSceneHost?

    private(set) var definition = LevelDefinition(grid: ["w"], queues: ["w1"])
    private(set) var state = FrogEngine.start(LevelDefinition(grid: ["w"], queues: ["w1"]))
    private(set) var mode: GameMode = .journey
    private(set) var isOver = false
    private(set) var isSelecting = false
    private(set) var stats = PlayStats()
    private(set) var layout = PlayLayout()
    /// PostScript name of Baloo 2 ExtraBold. Set it before `load`.
    var numberFontName: String?
    /// Reduce Motion: no shake, half the particles, no breathing.
    var isCalm = false
    /// The game stands still (pause, a card, an ad). The first frames are always drawn.
    var isHeld = false
    private var drawnFrames = 0
    private let backdrop = SKSpriteNode(texture: nil)
    private let ambient = Ambient()
    /// World 1 to 6: which small things float over the pond.
    var ambientWorld = 0 { didSet { ambient.set(world: ambientWorld) } }
    /// Candy Rain: points for one candy (remote config `rainPointsPerCandy`).
    var pointsPerCandy = 10
    /// The hat the frogs on pads wear ("" = none): `hat_<id>` from the asset catalog, as `opt.hat` in play.js.
    var hatName = ""
    /// Tutorial: only this line reacts.
    var guideLine: Int?
    private(set) var hintLine: Int?

    private var isLoaded = false
    private var version = 0
    private var settledVersion = -1
    private var settledValue = true

    // Clock.
    private var lastTime: TimeInterval = 0
    private var now: CGFloat = 0
    private var nextTick: CGFloat = 0
    private var streak = 0
    private var lastEat: CGFloat = -10
    private var curTick: CGFloat = FrogTiming.tickStart
    private var candyRun = 0
    private var lastPop: CGFloat = -10
    private var shake: CGFloat = 0
    private var danger: CGFloat = 0
    private var stuckAt: CGFloat = -1
    private var isWarned = false
    private var unlockAt: CGFloat = -10
    private var winAt: CGFloat = -1
    private var failAt: CGFloat = -1
    private var freeLickAt: CGFloat = -1
    private var freeLickPad = -1
    /// Big Lick chosen while tongues are still out: waits until they are back.
    private var waitingLickPad = -1
    private var isWaveAsked = false
    private var lickCounter = 0
    private var buffer: [Int] = []
    private var holdColor = Array(repeating: -2, count: FrogEngine.maxPads)

    // Things on the field.
    private let world = SKNode()
    private let field = SKSpriteNode(texture: nil)
    private let glow = SKSpriteNode(texture: nil)
    private var cols: [[CandyCell]] = []
    private var specials: [CandyCell] = []
    private var lines: [[FrogView]] = []
    private var padFrog: [FrogView?] = Array(repeating: nil, count: FrogEngine.maxPads)
    private var padLeaving: [FrogView?] = Array(repeating: nil, count: FrogEngine.maxPads)
    private var leavers: [FrogView] = []
    private var licks: [LickView] = []
    private var padNodes: [SKSpriteNode] = []
    private var padRings: [SKShapeNode] = []
    private var padGlows: [SKShapeNode] = []
    private var padX = Array(repeating: CGFloat(0), count: FrogEngine.maxPads)
    private var padBob = Array(repeating: CGFloat(0), count: FrogEngine.maxPads)
    private var padVB = Array(repeating: CGFloat(0), count: FrogEngine.maxPads)
    private var padBorn = Array(repeating: CGFloat(-1), count: FrogEngine.maxPads)
    private let snail = SKSpriteNode(texture: nil)
    private let snailBadge = SKSpriteNode(texture: nil)
    private var snailLabel: OutlinedLabel?
    private var snailOut: (t: CGFloat, x: CGFloat, y: CGFloat)?
    private var morePills: [SKSpriteNode] = []
    private var moreLabels: [OutlinedLabel] = []
    private let chain = SKSpriteNode(texture: nil)
    private let lockSprite = SKSpriteNode(texture: nil)
    private let pointerRing = SKShapeNode()
    private let pointerArrow = SKSpriteNode(texture: nil)
    private var linkShapes: [[SKShapeNode]] = []
    private var linkHearts: [SKSpriteNode] = []
    private var pairSeen: [(pair: Int, frog: FrogView)] = []
    private var tongues: [TongueNode] = []
    private var particles: [Particle] = []
    private var particleCursor = 0
    private var pops: [Pop] = []

    // MARK: Loading

    func load(_ definition: LevelDefinition, mode: GameMode = .journey) {
        self.definition = definition
        self.mode = mode
        state = FrogEngine.start(definition)
        version += 1
        isLoaded = true
        build()
    }

    override func didMove(to view: SKView) {
        backgroundColor = PlayColor.hex("#4fb2ee")
        if backdrop.parent == nil {
            backdrop.zPosition = -1000
            addChild(backdrop)
        }
        if ambient.root.parent == nil { addChild(ambient.root) }
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = 60
        if world.parent == nil { addChild(world) }
        if isLoaded { relayout() }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        if isLoaded && size.width > 1 && size.height > 1 && size != oldSize { relayout() }
    }

    /// The pond picture behind the field. `rect` is where the whole picture sits, in the field's own points (y down),
    /// so the part drawn here lines up with the same picture behind the HUD and the booster bar.
    func setBackdrop(_ image: UIImage?, rect: CGRect) {
        guard let image = image, rect.width > 1, rect.height > 1, size.height > 1 else { return }
        if backdrop.userData?["image"] as? UIImage !== image {
            backdrop.texture = SKTexture(image: image)
            backdrop.userData = ["image": image]
        }
        backdrop.size = rect.size
        backdrop.position = CGPoint(x: rect.midX, y: size.height - rect.midY)
    }

    private var screenHeight: CGFloat {
        if let height = view?.window?.windowScene?.screen.bounds.height, height > 0 { return height }
        return size.height + 300
    }

    /// Makes every node for a fresh level and starts the intro (start() in play.js).
    private func build() {
        world.removeAllChildren()
        if world.parent == nil { addChild(world) }
        let art = PlayArt.shared
        now = 0
        nextTick = 0
        streak = 0
        lastEat = -10
        candyRun = 0
        lastPop = -10
        shake = 0
        danger = 0
        stuckAt = -1
        isWarned = false
        unlockAt = -10
        winAt = -1
        failAt = -1
        freeLickAt = -1
        waitingLickPad = -1
        isWaveAsked = false
        isOver = false
        isSelecting = false
        hintLine = nil
        stats = PlayStats()
        buffer.removeAll()
        licks.removeAll(keepingCapacity: true)
        licks.reserveCapacity(64)
        leavers.removeAll()
        padFrog = Array(repeating: nil, count: FrogEngine.maxPads)
        padLeaving = Array(repeating: nil, count: FrogEngine.maxPads)
        padBob = Array(repeating: 0, count: FrogEngine.maxPads)
        padVB = Array(repeating: 0, count: FrogEngine.maxPads)
        padBorn = Array(repeating: -1, count: FrogEngine.maxPads)
        snailOut = nil

        computeLayout()
        field.zPosition = 0
        field.anchorPoint = .zero
        world.addChild(field)
        glow.texture = art.glow
        glow.anchorPoint = CGPoint(x: 0, y: 1)
        glow.zPosition = 5
        world.addChild(glow)

        specials = []
        cols = definition.cells.map { (column: [Candy]) -> [CandyCell] in
            column.map { (candy: Candy) -> CandyCell in
                let cell = CandyCell(candy, size: layout.cell)
                world.addChild(cell.node)
                if candy.isFree { specials.append(cell) }
                return cell
            }
        }
        // The picture drops in, column by column.
        let w = CGFloat(definition.width)
        for (x, column) in cols.enumerated() {
            for (row, cell) in column.enumerated() {
                let rowPart: CGFloat = CGFloat(row) * 0.5 + CGFloat(x % 2) * 0.8
                let sidePart: CGFloat = abs(CGFloat(x) - w / 2) * 0.25
                cell.off = CGFloat(definition.height) + 4 + rowPart + sidePart
                cell.vy = 0
                cell.isIntro = true
            }
        }

        padNodes = []
        padRings = []
        padGlows = []
        for _ in 0..<FrogEngine.maxPads {
            let pad = SKSpriteNode(texture: art.sprite("pad"))
            pad.zPosition = 6
            world.addChild(pad)
            padNodes.append(pad)
            let ring = SKShapeNode()
            ring.lineWidth = 3
            ring.fillColor = .clear
            ring.zPosition = 7
            ring.isHidden = true
            world.addChild(ring)
            padRings.append(ring)
            let light = SKShapeNode()
            light.strokeColor = .clear
            light.fillColor = PlayColor.yellowRing
            light.zPosition = 5.9
            light.isHidden = true
            world.addChild(light)
            padGlows.append(light)
        }
        snail.texture = art.sprite("snail")
        snail.anchorPoint = CGPoint(x: 0.5, y: 0.14)
        snail.zPosition = 8
        snail.isHidden = true
        world.addChild(snail)
        snailBadge.texture = art.badgePink
        snailBadge.zPosition = 8.5
        snailBadge.isHidden = true
        world.addChild(snailBadge)
        let label = OutlinedLabel(fontName: numberFontName, size: 18, edge: PlayColor.hex("#8a0f3a"), edgeShare: 0.18)
        label.zPosition = 0.1
        snailBadge.addChild(label)
        snailLabel = label

        lines = definition.lines.map { (frogs: [Frog]) -> [FrogView] in
            frogs.map { (frog: Frog) -> FrogView in
                let view = FrogView(frog, frogSize: layout.frog, fontName: numberFontName)
                world.addChild(view.root)
                if frog.sleep > 0 { addSleepParts(view) }
                return view
            }
        }
        for (q, line) in lines.enumerated() {
            for (i, f) in line.enumerated() {
                let p = layout.slot(q, i)
                f.x = p.x
                f.y = p.y + 60 + CGFloat(i) * 30
                f.s = p.s
                f.a = 0
            }
        }

        morePills = []
        moreLabels = []
        for _ in definition.lines {
            let pill = SKSpriteNode(texture: art.pill)
            pill.size = CGSize(width: 32, height: 18)
            pill.zPosition = 16
            pill.isHidden = true
            let text = OutlinedLabel(fontName: numberFontName, size: 13, edge: PlayColor.hex("#0a1838"), edgeShare: 0.01)
            text.zPosition = 0.1
            pill.addChild(text)
            world.addChild(pill)
            morePills.append(pill)
            moreLabels.append(text)
        }
        chain.zPosition = 16
        chain.isHidden = true
        world.addChild(chain)
        lockSprite.texture = art.sprite("lock")
        lockSprite.zPosition = 16.5
        lockSprite.isHidden = true
        world.addChild(lockSprite)

        pointerRing.lineWidth = 4
        pointerRing.fillColor = .clear
        pointerRing.zPosition = 18
        pointerRing.isHidden = true
        world.addChild(pointerRing)
        pointerArrow.texture = art.arrow
        pointerArrow.size = CGSize(width: 40, height: 44)
        pointerArrow.zPosition = 18.5
        pointerArrow.isHidden = true
        world.addChild(pointerArrow)

        linkShapes = []
        linkHearts = []
        pairSeen.removeAll()
        pairSeen.reserveCapacity(16)
        if !definition.pairs.isEmpty {
            for _ in 0..<3 {
                var shapes: [SKShapeNode] = []
                for (color, width) in [("#7a1040", CGFloat(10)), ("#ff5c8f", CGFloat(6.5)), ("#ffc0d4", CGFloat(2))] {
                    let shape = SKShapeNode()
                    shape.strokeColor = PlayColor.hex(color)
                    shape.lineWidth = width
                    shape.lineCap = .round
                    shape.fillColor = .clear
                    shape.zPosition = 17 + CGFloat(shapes.count) * 0.01
                    shape.isHidden = true
                    world.addChild(shape)
                    shapes.append(shape)
                }
                linkShapes.append(shapes)
            }
            for _ in 0..<6 {
                let heart = SKSpriteNode(texture: art.heart)
                heart.zPosition = 17.5
                heart.isHidden = true
                world.addChild(heart)
                linkHearts.append(heart)
            }
        }

        tongues = (0..<10).map { (_: Int) -> TongueNode in TongueNode(parent: world) }
        particles = (0..<260).map { (_: Int) -> Particle in
            let p = Particle()
            p.node.isHidden = true
            world.addChild(p.node)
            return p
        }
        pops = (0..<6).map { (_: Int) -> Pop in
            let pop = Pop(fontName: numberFontName)
            world.addChild(pop.label)
            return pop
        }
        relayout()
        warmUp()
    }

    /// Everything this level can show, ready before the first tap.
    private func warmUp() {
        let frogs = definition.lines.flatMap { $0 }
        var names = ["pad", "pad_gold", "lock"]
        if definition.snail > 0 { names.append("snail") }
        if frogs.contains(where: { $0.isMystery }) { names.append("sack") }
        if !hatName.isEmpty { names.append("hat_" + hatName) }
        PlayArt.shared.preload(colors: Set(frogs.map { $0.color }), sprites: names)
        let most = frogs.map { $0.belly }.max() ?? 0
        if most > 0 { lines.first?.first?.number.warmUp((0...most).map { "\($0)" } + ["?"]) }
        for (index, color) in PlayColor.combo.enumerated() {
            pops.first?.label.warmUp([PlayText.t("combo.\(index + 1)")], fill: color)
        }
        pops.first?.label.warmUp(["+5"], fill: PlayColor.gold)
    }

    private func addSleepParts(_ f: FrogView) {
        let badge = SKSpriteNode(texture: PlayArt.shared.badgeBlue)
        badge.zPosition = 0.6
        badge.isHidden = true
        f.root.addChild(badge)
        let text = OutlinedLabel(fontName: numberFontName, size: 15, edge: PlayColor.hex("#2a2f7a"), edgeShare: 0.16)
        text.zPosition = 0.1
        badge.addChild(text)
        f.badge = badge
        f.badgeLabel = text
        f.zzz = (0..<3).map { (_: Int) -> OutlinedLabel in
            let z = OutlinedLabel(fontName: numberFontName, size: 14, edge: PlayColor.hex("#38407a"), edgeShare: 0.28)
            z.set("z")
            z.zPosition = 0.7
            z.isHidden = true
            f.root.addChild(z)
            return z
        }
    }

    private func computeLayout() {
        let w = max(size.width, 2)
        let h = max(size.height, 2)
        layout = PlayLayout(width: w, height: h, screenHeight: screenHeight, columns: definition.width,
                            rows: definition.height, lines: definition.lines.count, pads: state.padCount)
    }

    /// New size (or new pads): the static picture, sizes of candies and frogs, the paths of the pad rings.
    private func relayout() {
        guard size.width > 1, size.height > 1 else { return }
        computeLayout()
        field.texture = PlayArt.fieldImage(layout, columns: definition.width, rows: definition.height)
        field.size = size
        field.position = .zero
        glow.size = CGSize(width: layout.cell * CGFloat(definition.width) + 8, height: 19)
        glow.position = CGPoint(x: layout.pictureLeft - 4, y: Y(layout.baseY + 1))
        for column in cols { for cell in column { cell.resize(layout.cell) } }
        for line in lines { for f in line { f.resize(layout.frog) } }
        for f in padFrog { f?.resize(layout.frog) }
        for f in padLeaving { f?.resize(layout.frog) }
        for i in 0..<FrogEngine.maxPads { padX[i] = layout.padX[i] }
        shapePadRings()
        snail.size = CGSize(width: layout.frog * 0.98, height: layout.frog * 0.98)
        snailBadge.size = CGSize(width: 30, height: 30)
        let lock = definition.lock
        if lock >= 0, layout.laneX.indices.contains(lock) {
            let rect = layout.laneRect(lock)
            chain.texture = PlayArt.chainImage(width: rect.width, height: rect.height)
            chain.size = rect.size
            chain.position = CGPoint(x: rect.midX, y: Y(rect.midY))
        }
        let ring = CGMutablePath()
        ring.addEllipse(in: CGRect(x: -layout.frog * 0.45, y: -layout.frog * 0.50, width: layout.frog * 0.90, height: layout.frog))
        pointerRing.path = ring
        for (q, pill) in morePills.enumerated() where layout.laneX.indices.contains(q) {
            pill.position = CGPoint(x: layout.laneX[q], y: Y(layout.boostY - 13))
        }
        host?.sceneLayoutChanged()
    }

    private func shapePadRings() {
        layout.placePads(state.padCount)
        let z = layout.padGap * 1.13
        let ring = CGMutablePath()
        ring.addEllipse(in: CGRect(x: -z * 0.47, y: -z * 0.245, width: z * 0.94, height: z * 0.49))
        let light = CGMutablePath()
        light.addEllipse(in: CGRect(x: -z * 0.60, y: -z * 0.30, width: z * 1.2, height: z * 0.6))
        for i in 0..<FrogEngine.maxPads {
            padRings[i].path = ring
            padGlows[i].path = light
        }
    }

    @inline(__always) private func Y(_ y: CGFloat) -> CGFloat { return layout.height - y }

    private func cellXY(_ x: Int, _ row: CGFloat) -> CGPoint { return layout.cellXY(x, row) }

    private func mouth(_ f: FrogView) -> CGPoint {
        return CGPoint(x: f.x, y: f.y - layout.frog * f.s * 0.572)
    }

    // MARK: Questions from the board

    /// Busy means something still moves that the rules care about (busy() in play.js).
    var isBusy: Bool {
        if !licks.isEmpty || isInFlight || !leavers.isEmpty { return true }
        for i in 0..<FrogEngine.maxPads {
            if padLeaving[i] != nil { return true }
            if let f = padFrog[i], !f.rides.isEmpty { return true }
        }
        return !isSettled
    }

    var hasLicksInFlight: Bool { return !licks.isEmpty }

    var hasFrogOnPad: Bool { return padFrog.contains { $0 != nil } }

    var isSettled: Bool {
        if settledVersion != version {
            settledVersion = version
            settledValue = FrogEngine.isSettled(definition, state)
        }
        return settledValue
    }

    private var isInFlight: Bool {
        for f in padFrog where f?.phase == .hop { return true }
        return false
    }

    /// For VoiceOver and the UI tests: the tap target of each line, in view points from the top left.
    func laneFrames() -> [CGRect] {
        return layout.laneX.indices.map { layout.laneHit($0) }
    }

    func padFrames() -> [CGRect] {
        return (0..<state.padCount).map { layout.padRect($0) }
    }

    func laneDescription(_ q: Int) -> String {
        guard lines.indices.contains(q), let f = lines[q].first else { return PlayText.t("a11y.empty", n: q + 1) }
        let hidden = f.frog.isMystery && f.reveal < 0.5
        var parts = [PlayText.t("a11y.queue", ["n": "\(q + 1)", "c": hidden ? "?" : PlayText.colorName(f.color),
                                               "b": hidden ? "?" : "\(f.frog.belly)", "k": "\(max(0, lines[q].count - 1))"])]
        // Why a tap would not work (R01 B-024).
        if state.isLocked && q == definition.lock { parts.append(PlayText.t("a11y.chained")) }
        if state.sleep.indices.contains(q), state.sleep[q] > 0 { parts.append(PlayText.t("a11y.asleep", n: state.sleep[q])) }
        if f.frog.pair > 0 { parts.append(PlayText.t("a11y.friends")) }
        return parts.joined(separator: ", ")
    }

    func padDescription(_ i: Int) -> String {
        if state.hasSnail && i == definition.pads - 1 {
            return PlayText.t("a11y.pad", ["n": "\(i + 1)", "s": PlayText.t("a11y.snail")])
        }
        let pad = state.pads.indices.contains(i) ? state.pads[i] : Pad()
        let what = pad.isEmpty ? "-" : "\(PlayText.colorName(pad.color)) \(pad.belly)"
        return PlayText.t("a11y.pad", ["n": "\(i + 1)", "s": what])
    }

    // MARK: Input

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // R01 B-021: every finger counts, not only the first of the set.
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            let point = touch.location(in: self)
            pointer(point.x, Y(point.y))
        }
    }

    private func pointer(_ x: CGFloat, _ y: CGFloat) {
        guard isLoaded, !isOver, !isHeld else { return }
        if isSelecting {
            for i in 0..<state.padCount where abs(x - padX[i]) < layout.padGap / 2 && y < layout.padY + 24
                && y > layout.padY - layout.frog * 1.1 {
                chooseBigLick(pad: i)
                return
            }
        }
        if y > layout.laneTop - 10 && y < layout.boostY + 2 {
            for q in layout.laneX.indices where abs(x - layout.laneX[q]) < layout.laneWidth / 2 {
                if isSelecting { setSelect(false) }
                tapLine(q)
                return
            }
        }
        if isSelecting { setSelect(false) }
    }

    /// The player chose a frog for the Big Lick (finger or VoiceOver). Pays only when the lick really starts.
    func chooseBigLick(pad: Int) {
        guard isSelecting, !isOver, pad >= 0, pad < FrogEngine.maxPads, padFrog[pad] != nil else { return }
        if licks.isEmpty {
            if useBigLick(pad: pad, isFree: false) { host?.sceneBigLickDone() } else { wobble(padFrog[pad]) }
        } else {
            waitingLickPad = pad
        }
    }

    /// A tap on a line. Never waits for an animation. A tap while all pads are full but somebody still eats is kept,
    /// at most 3 of them, and carried out when a pad gets free.
    @discardableResult
    func tapLine(_ q: Int, quiet: Bool = false) -> Bool {
        guard isLoaded, !isOver, !isHeld, lines.indices.contains(q) else { return false }
        let why = FrogEngine.blocked(definition, state, q)
        let front = lines[q].first
        if let guide = guideLine, guide != q, !quiet {
            wobble(front)
            return false
        }
        if why != .none {
            wobble(front)
            switch why {
            case .tooFewPads:
                let partner = FrogEngine.partner(definition, state, q)
                if isBusy && buffer.count < 3 && !buffer.contains(q) {
                    buffer.append(q)
                    front?.isQueued = true
                    return true
                }
                host?.sceneToast(partner == .none ? "play.wait" : "play.pairpads", n: nil)
                danger = 1
            case .asleep:
                var hops = state.sleep[q]
                if case .line(let other) = FrogEngine.partner(definition, state, q) { hops = max(hops, state.sleep[other]) }
                host?.sceneToast("play.asleep", n: hops)
            case .lineLocked:
                host?.sceneToast("play.locked", n: nil)
            case .partnerNotInFront:
                host?.sceneToast("play.pair", n: nil)
            case .emptyLine, .none:
                break
            }
            if why.rawValue > 1 { host?.scenePlay(.ribbitLow, volume: 1) }
            return false
        }
        guard let hops = FrogEngine.tap(definition, &state, line: q) else { return false }
        version += 1
        stats.taps += 1
        hintLine = nil
        for (i, hop) in hops.enumerated() {
            guard lines.indices.contains(hop.line), !lines[hop.line].isEmpty else { continue }
            let f = lines[hop.line].removeFirst()
            if let old = padLeaving[hop.pad] {
                beginLeave(old, quick: true)
                padLeaving[hop.pad] = nil
            }
            if let old = padFrog[hop.pad] {
                // Its last candy is still on the way: let it go now, the candy is eaten anyway.
                beginLeave(old, quick: true)
            }
            f.isQueued = false
            f.reveal = 1
            padFrog[hop.pad] = f
            f.pad = hop.pad
            f.phase = .hop
            f.t0 = now + CGFloat(i) * 0.04
            f.fx = f.x
            f.fy = f.y
            f.fs = f.s
            f.expression = .happy
            f.isAsleep = false
            f.badge?.isHidden = true
            for z in f.zzz { z.isHidden = true }
            squash(f, 0.3)
            if f.tongue == nil, let tongue = tongues.first(where: { $0.isFree }) {
                tongue.isFree = false
                f.tongue = tongue
            }
        }
        stats.peakPads = max(stats.peakPads, padFrog.filter { $0 != nil }.count)
        host?.scenePlay(.hop, volume: 1)
        host?.sceneHaptic(.light)
        host?.sceneDidMove(line: q)
        if guideLine == q { guideLine = nil }
        return true
    }

    private func wobble(_ f: FrogView?) {
        if let f = f {
            f.shakeAt = now
            squash(f, 0.18)
        }
        host?.sceneHaptic(.rigid)
    }

    private func squash(_ f: FrogView, _ v: CGFloat) {
        f.vs += v * (isCalm ? 0.5 : 1)
    }

    // MARK: Boosters and rescue. Each returns false when it did nothing, so that no booster is used up.

    func setSelect(_ on: Bool) {
        guard on != isSelecting else { return }
        isSelecting = on
        host?.sceneSelecting(on)
    }

    func addPad(countsAsBooster: Bool = true) -> Bool {
        guard let next = FrogEngine.addPad(definition, state) else { return false }
        state = next
        version += 1
        if countsAsBooster { stats.boosters += 1 }
        isOver = false
        failAt = -1
        stuckAt = -1
        shapePadRings()
        let i = state.padCount - 1
        padX[i] = layout.padX[i]
        padBorn[i] = now
        host?.scenePlay(.splash, volume: 1)
        rings(padX[i], layout.padYs[i], 3)
        burst(padX[i], layout.padYs[i] - 10, .drop, PlayColor.hex("#bff4ff"), 10)
        host?.sceneLayoutChanged()
        return true
    }

    /// What the solver needs for Hint and Shuffle. Nil while candies are still on their way.
    func snapshot() -> (definition: LevelDefinition, state: BoardState, version: Int)? {
        guard isLoaded, !isOver || stuckAt >= 0, licks.isEmpty else { return nil }
        return (definition, state, version)
    }

    func isCurrent(_ v: Int) -> Bool { return v == version }

    /// Bold candy shapes switched on or off: new textures for the candies already on the field.
    func refreshCandyTextures() {
        let art = PlayArt.shared
        for column in cols {
            for cell in column { cell.node.texture = art.candy(cell.candy) }
        }
    }

    /// A booster that worked outside the scene (Hint): it costs the third star.
    func countBooster() { stats.boosters += 1 }

    func showHint(line: Int, version v: Int) -> Bool {
        guard v == version, lines.indices.contains(line) else { return false }
        hintLine = line
        return true
    }

    func applyShuffle(_ d: LevelDefinition, _ s: BoardState, version v: Int) -> Bool {
        guard v == version, !isOver else { return false }
        var pool: [FrogView] = lines.flatMap { $0 }
        var next: [[FrogView]] = []
        for frogs in d.lines {
            var line: [FrogView] = []
            for frog in frogs {
                if let k = pool.firstIndex(where: { $0.frog == frog }) {
                    let view = pool.remove(at: k)
                    if frog.isMystery { view.reveal = 0 }
                    view.frog = frog
                    squash(view, 0.35)
                    line.append(view)
                } else {
                    let view = FrogView(frog, frogSize: layout.frog, fontName: numberFontName)
                    world.addChild(view.root)
                    line.append(view)
                }
            }
            next.append(line)
        }
        for view in pool { view.root.removeFromParent() }
        definition = d
        state = s
        version += 1
        lines = next
        stats.boosters += 1
        buffer.removeAll()
        stuckAt = -1
        hintLine = nil
        host?.scenePlay(.hop, volume: 1)
        return true
    }

    /// Big Lick: the frog on this pad reaches its colour anywhere. The candies go one after another, 34 to 90 ms each.
    @discardableResult
    func useBigLick(pad: Int, isFree: Bool) -> Bool {
        guard pad >= 0, pad < FrogEngine.maxPads, let f = padFrog[pad], f.phase == .pad, licks.isEmpty,
              let result = FrogEngine.bigLick(definition, state, pad: pad) else { return false }
        setSelect(false)
        if !isFree { stats.boosters += 1 }
        isOver = false
        failAt = -1
        stuckAt = -1
        let base = now + 0.26
        let count = result.steps.count
        let dt = clamp(0.9 / CGFloat(max(1, count)), 0.034, 0.09)
        let columns = cols
        squash(f, 0.5)
        host?.scenePlay(.ribbit, volume: 1)
        f.isBig = true
        shake = isCalm ? 0 : 5
        definition = result.definition
        state = result.state
        version += 1
        for (i, step) in result.steps.enumerated() {
            guard columns.indices.contains(step.column), columns[step.column].indices.contains(step.row) else { continue }
            let cell = columns[step.column][step.row]
            if step.kind == .eat { cell.isClaimed = true }
            lickCounter += 1
            let t0 = base + CGFloat(i) * dt
            licks.append(LickView(id: lickCounter, frog: f, cell: cell, column: step.column, kind: step.kind, code: step.candy.code,
                                  t0: t0, t1: t0 + dt * 0.55, left: f.left - i - 1, pad: pad, isBig: true))
        }
        nextTick = base + CGFloat(count) * dt + 0.16
        f.left -= count
        return true
    }

    /// The rescue after a loss: one more pad (not a booster), then a free Big Lick for the frog with most belly left.
    func rescue() {
        stats.revives += 1
        _ = addPad(countsAsBooster: false)
        isOver = false
        failAt = -1
        stuckAt = -1
        var best = -1
        var most = -1
        for i in 0..<FrogEngine.maxPads {
            if let f = padFrog[i], f.phase == .pad, f.left > most {
                most = f.left
                best = i
            }
        }
        if best >= 0 {
            freeLickPad = best
            freeLickAt = now + 0.42
        }
    }

    // MARK: Clock

    override func update(_ currentTime: TimeInterval) {
        let dt = lastTime == 0 ? CGFloat(1.0 / 60) : CGFloat(min(0.048, max(0, currentTime - lastTime)))
        lastTime = currentTime
        guard isLoaded, size.width > 1 else { return }
        if isHeld && drawnFrames >= 3 { return }
        drawnFrames += 1
        #if DEBUG
        FrameProbe.frame(eating: !licks.isEmpty || isInFlight || !leavers.isEmpty)
        if FrameProbe.isAutoTap, drawnFrames > 60, drawnFrames % 30 == 0, !lines.isEmpty { _ = tapLine((drawnFrames / 30) % lines.count) }
        FrameProbe.part("step") { step(dt) }
        FrameProbe.part("render") { render() }
        #else
        step(dt)
        render()
        #endif
    }

    private func step(_ dt: CGFloat) {
        now += dt
        let n = now
        ambient.update(time: n, size: size, isCalm: isCalm)

        // Hops and pads.
        for i in 0..<FrogEngine.maxPads {
            padX[i] += (layout.padX[i] - padX[i]) * min(1, dt / 0.09)
            padVB[i] += (-padBob[i] * 260 - padVB[i] * 13) * dt
            padBob[i] += padVB[i] * dt
            guard let f = padFrog[i] else { continue }
            let px = padX[i], py = layout.padYs[i]
            if f.phase == .hop {
                let t = (n - f.t0 - FrogTiming.hopSquash) / FrogTiming.hop
                if t >= 1 {
                    f.phase = .pad
                    f.x = px
                    f.y = py
                    f.s = 1
                    f.rot = 0
                    f.stretch = 0
                    f.expression = .idle
                    squash(f, 0.55)
                    padVB[i] = 60
                    rings(px, py + 6, 2)
                    burst(px, py + 4, .drop, PlayColor.hex("#cdf6ff"), 7)
                    host?.scenePlay(.splashSoft, volume: 1)
                    host?.sceneHaptic(.medium)
                    if nextTick < n + 0.04 { nextTick = n + 0.04 }
                } else if t >= 0 {
                    f.x = lerp(f.fx, px, t)
                    f.s = lerp(f.fs, 1, t)
                    f.y = lerp(f.fy, py, easeInOut(t)) - sin(t * .pi) * layout.frog * 0.85
                    f.rot = sin(t * .pi * 2) * 0.10 * (px > f.fx ? 1 : -1)
                    f.stretch = sin(t * .pi) * 0.16
                }
            } else {
                f.x = px
                f.y = py + padBob[i] * 0.25
                f.rot *= 0.8
                f.stretch = 0
            }
        }

        // Rule ticks.
        // A Big Lick that is due holds the next tick, so the tongues get home and the lick is never lost.
        let isLickDue = waitingLickPad >= 0 || (freeLickAt >= 0 && n >= freeLickAt)
        if n >= nextTick && !isOver && n > FrogTiming.firstTick && !isLickDue { ruleTick() }
        if isLickDue && licks.isEmpty {
            if waitingLickPad >= 0 {
                let pad = waitingLickPad
                waitingLickPad = -1
                if isSelecting, useBigLick(pad: pad, isFree: false) { host?.sceneBigLickDone() }
            } else {
                freeLickAt = -1
                _ = useBigLick(pad: freeLickPad, isFree: true)
            }
        }

        // Licks that reach their candy.
        var i = 0
        while i < licks.count {
            if !licks[i].isDone && n >= licks[i].t1 {
                licks[i].isDone = true
                contact(licks[i])
            }
            i += 1
        }
        licks.removeAll { $0.isDone }

        // Candies fall.
        for x in 0..<cols.count {
            let column = cols[x]
            for (index, c) in column.enumerated() {
                if c.off > 0 || c.vy != 0 {
                    c.vy += FrogTiming.fallGravity * dt
                    c.off -= c.vy * dt
                    if c.off <= 0 {
                        c.off = 0
                        if c.vy > 3.2 {
                            c.vy = -c.vy * FrogTiming.fallBounce
                            c.off = 0.001
                            if c.isIntro && index == 0 {
                                c.isIntro = false
                                if x % 3 == 0 { host?.scenePlay(.candyPop(run: 0), volume: 0.25) }
                            }
                        } else {
                            c.vy = 0
                        }
                    }
                }
                if c.scale != 1 { c.scale += (1 - c.scale) * min(1, dt / 0.08) }
            }
        }

        // Frogs.
        for (q, line) in lines.enumerated() {
            for (k, f) in line.enumerated() {
                frogSprings(f, dt)
                let p = layout.slot(q, k)
                let e = min(1, dt / 0.095)
                f.x += (p.x - f.x) * e
                f.y += (p.y - f.y) * e
                f.s += (p.s - f.s) * e
                f.a += (p.a - f.a) * e
                if k == 0 && f.reveal < 1 {
                    if f.reveal == 0 {
                        squash(f, 0.4)
                        host?.scenePlay(.unlock, volume: 0.5)
                        host?.sceneHaptic(.light)
                        burst(f.x, f.y - layout.frog * 0.4, .spark, PlayColor.gold, 8)
                    }
                    let wasHidden = f.reveal < 0.5
                    f.reveal = min(1, f.reveal + dt / 0.26)
                    if wasHidden && f.reveal >= 0.5 { host?.sceneLayoutChanged() }   // new VoiceOver label
                }
            }
        }
        for p in 0..<FrogEngine.maxPads {
            if let f = padFrog[p] {
                frogSprings(f, dt)
                tongue(f, dt)
                if f.phase == .pad {
                    let eating = !licks.isEmpty || !f.rides.isEmpty || f.tip != nil
                    f.waited = eating ? 0 : f.waited + dt
                }
            }
            if let f = padLeaving[p] {
                frogSprings(f, dt)
                tongue(f, dt)
                if n >= f.goAt && f.rides.isEmpty && f.tip == nil {
                    beginLeave(f, quick: false)
                    padLeaving[p] = nil
                }
            }
        }
        for f in leavers {
            frogSprings(f, dt)
            let t = (n - f.lt) / FrogTiming.leaveHop
            if t >= 1 {
                f.isGone = true
                rings(f.lx2, f.ly2, 3)
                burst(f.lx2, f.ly2 - 4, .drop, PlayColor.hex("#d8f8ff"), 12)
                host?.scenePlay(.splash, volume: 1)
            } else {
                f.x = lerp(f.lx, f.lx2, t)
                f.y = lerp(f.ly, f.ly2 + layout.frog * 0.5, t) - sin(min(1, t * 1.05) * .pi) * layout.frog * 1.05
                f.rot = f.dir * t * t * 1.5
                f.s = 1.05 - t * 0.35
                f.stretch = 0.12
                f.a = t > 0.86 ? 1 - (t - 0.86) / 0.14 : 1
            }
        }
        for f in leavers where f.isGone {
            f.root.removeFromParent()
            if let tongue = f.tongue {
                tongue.hide()
                tongue.isFree = true
                f.tongue = nil
            }
        }
        leavers.removeAll { $0.isGone }
        if var out = snailOut {
            out.t += dt
            snailOut = out.t > 1.5 ? nil : out
        }

        // Particles and words.
        for p in particles where p.isAlive {
            p.t += dt
            if p.t < 0 { continue }
            p.vy += p.g * dt
            p.x += p.vx * dt
            p.y += p.vy * dt
            p.r += p.vr * dt
            if p.t >= p.life {
                p.isAlive = false
                p.node.isHidden = true
            }
        }
        for pop in pops where pop.isAlive {
            pop.t += dt
            if pop.t >= pop.life {
                pop.isAlive = false
                pop.label.isHidden = true
            }
        }
        shake *= pow(0.86, dt / 0.016)
        danger = max(0, danger - dt / 0.9)

        // Taps that wait for a pad.
        if !buffer.isEmpty && !isOver {
            let q = buffer[0]
            if FrogEngine.blocked(definition, state, q) == .none {
                buffer.removeFirst()
                tapLine(q, quiet: true)
            } else if !isBusy {
                for line in buffer where lines.indices.contains(line) { lines[line].first?.isQueued = false }
                buffer.removeAll()
            }
        }
        checkEnd()
    }

    private func frogSprings(_ f: FrogView, _ dt: CGFloat) {
        // R01-01: this spring gets unstable below about 27 frames per second. Small steps keep it calm at any speed.
        let steps = max(1, Int((dt / FrogTiming.springStep).rounded(.up)))
        let h = dt / CGFloat(steps)
        for _ in 0..<steps {
            f.vs += (-f.sq * FrogTiming.frogSpring - f.vs * FrogTiming.frogDamping) * h
            f.sq = clamp(f.sq + f.vs * h * 6, -0.35, 0.35)
        }
        f.blinkIn -= dt
        if f.blinkIn < 0 {
            f.blinkFor = 0.13
            f.blinkIn = 1.8 + CGFloat.random(in: 0...3.6)
        }
        if f.blinkFor > 0 { f.blinkFor -= dt }
        f.shown += (CGFloat(f.n) - f.shown) * min(1, dt / 0.04)
        f.full += (clamp(1 - CGFloat(f.n) / CGFloat(max(1, f.frog.belly)), 0, 1) - f.full) * min(1, dt / 0.09)
        if f.numberPop > 0 { f.numberPop -= dt / 0.16 }
        var k = 0
        while k < f.rides.count {
            if now >= f.rides[k].t0 + f.rides[k].duration {
                squash(f, 0.16)
                f.rides.remove(at: k)
            } else {
                k += 1
            }
        }
    }

    private func ruleTick() {
        var hasHold = false
        var any = false
        for i in 0..<state.padCount {
            holdColor[i] = -2
            guard let f = padFrog[i] else { continue }
            if f.phase == .hop {
                holdColor[i] = state.pads[i].color
                state.pads[i].color = -1
                hasHold = true
            } else {
                any = true
            }
        }
        if !any && hasHold {
            restoreHolds()
            nextTick = now + 0.03
            return
        }
        let result = FrogEngine.tick(definition, &state)
        restoreHolds()
        if now - lastEat > FrogTiming.streakPause { streak = 0 }
        let dt = FrogTiming.tick(streak: streak, isTapWaiting: !buffer.isEmpty)
        if result.licks.isEmpty {
            nextTick = now + 0.04
            return
        }
        version += 1
        streak += 1
        lastEat = now
        nextTick = now + dt
        curTick = dt
        for e in result.licks {
            guard cols.indices.contains(e.column), let c = cols[e.column].first(where: { !$0.isClaimed }) else { continue }
            let fr = e.pad >= 0 ? padFrog[e.pad] : nil
            let stagger = e.pad >= 0 ? CGFloat(e.pad) / 5 * 0.5 * dt : 0
            if e.kind != .ice { c.isClaimed = true }
            fr?.left = e.left
            lickCounter += 1
            licks.append(LickView(id: lickCounter, frog: fr, cell: c, column: e.column, kind: e.kind, code: e.candy.code,
                                  t0: now + stagger, t1: now + stagger + dt * FrogTiming.tongueReach, left: e.left,
                                  pad: e.pad, isBig: false))
        }
        if result.snailLeft {
            let last = max(0, definition.pads - 1)
            snailOut = (0, padX[last], layout.padYs[last])
            host?.scenePlay(.unlock, volume: 1)
            host?.sceneHaptic(.light)
        }
    }

    private func restoreHolds() {
        for i in 0..<state.padCount where holdColor[i] != -2 {
            state.pads[i].color = holdColor[i]
            holdColor[i] = -2
        }
    }

    private func contact(_ lick: LickView) {
        let c = lick.cell
        let x = lick.column
        let index = cols.indices.contains(x) ? (cols[x].firstIndex(where: { $0 === c }) ?? -1) : -1
        let p = cellXY(x, CGFloat(max(0, index)))
        let f = lick.frog
        let colorIndex = lick.code & 15
        if now - lastPop > 0.9 { candyRun = 0 }
        lastPop = now
        candyRun += 1
        if lick.kind == .ice {
            c.crack()
            c.scale = 1.25
            burst(p.x, p.y, .ice, PlayColor.hex("#e6fbff"), 8)
            host?.scenePlay(.iceCrack, volume: 1)
            if let f = f {
                f.n = max(0, f.n - 1)
                f.numberPop = 1
            }
        } else {
            if index >= 0 {
                cols[x].remove(at: index)
                c.node.removeFromParent()
                for k in index..<cols[x].count {
                    let above = cols[x][k]
                    above.off += 1
                    if above.vy < 0 { above.vy = 0 }
                    if k == index { above.scale = 1.10 }
                }
            }
            stats.eaten += 1
            stats.score += CandyRainScore.points(forRun: candyRun, perCandy: pointsPerCandy)
            if lick.kind == .gold {
                stats.gold += 1
                burst(p.x, p.y, .star, PlayColor.gold, 10)
                host?.sceneGoldEaten(at: p)
                pop("+5", p.x, p.y, PlayColor.gold, 20, big: false)
            } else if lick.kind == .key {
                burst(p.x, p.y, .star, PlayColor.gold, 16)
                host?.scenePlay(.unlock, volume: 1)
                unlockAt = now
            } else {
                burst(p.x, p.y, .shard, PlayColor.base(colorIndex), isCalm ? 2 : 4, PlayColor.light(colorIndex))
                spawn(.flash, p.x, p.y, 0, 0, 0, 0, 0.15, layout.cell * 0.75, PlayColor.light(colorIndex))
                host?.scenePlay(.candyPop(run: candyRun), volume: 1)
                if let f = f {
                    f.n = max(0, f.n - 1)
                    f.numberPop = 1
                }
            }
            if let f = f, f.phase != .leave {
                f.rides.append(Ride(code: lick.code, t0: now, duration: FrogTiming.candyRide * (lick.isBig ? 1.1 : 1)))
            }
            if let level = FrogTiming.comboSteps.firstIndex(of: candyRun) {
                let lv = level + 1
                pop(PlayText.t("combo.\(lv)"), layout.width / 2, layout.topY + (layout.baseY - layout.topY) * 0.45,
                    PlayColor.combo[level], 30 + CGFloat(lv) * 4, big: true)
                host?.scenePlay(.combo(lv), volume: 1)
                host?.sceneHaptic(.medium)
                shake = isCalm ? 0 : 2 + CGFloat(lv)
            }
        }
        // Ice, gold and key are always felt, plain candies softly (GAME-DESIGN 8, R01 B-049).
        let isSpecial = lick.kind == .ice || lick.kind == .gold || lick.kind == .key
        host?.sceneHaptic(isSpecial || candyRun % 3 == 0 ? .light : .soft)
        host?.scenePlay(.tongueFlick, volume: 0.35)
        host?.sceneProgress(Double(state.eaten) / Double(max(1, definition.total)))
        guard let frog = f, frog.phase != .leave else { return }
        if frog.tip == nil { frog.tip = TongueTip(x: p.x, y: p.y) }
        frog.lastLickAt = now
        if lick.left == 0 && !licks.contains(where: { !$0.isDone && $0.frog === frog }) && lick.pad >= 0 {
            frog.expression = .full
            frog.goAt = now + FrogTiming.candyRide + FrogTiming.burpPause
            if padFrog[lick.pad] === frog {
                padFrog[lick.pad] = nil
                if let old = padLeaving[lick.pad] { beginLeave(old, quick: true) }
                padLeaving[lick.pad] = frog
            }
        }
    }

    private func beginLeave(_ f: FrogView, quick: Bool) {
        guard f.phase != .leave else { return }
        f.phase = .leave
        f.lt = now
        f.lx = f.x
        f.ly = f.y
        f.dir = f.x < layout.width / 2 ? -1 : 1
        f.lx2 = f.x + f.dir * layout.frog * 0.75
        f.ly2 = layout.padY + layout.frog * 0.28
        f.expression = .happy
        f.tip = nil
        f.rides.removeAll(keepingCapacity: true)
        f.tongue?.hide()
        leavers.append(f)
        if !quick {
            host?.scenePlay(.burp, volume: 1)
            spawn(.burp, f.x + f.dir * -6, f.y - layout.frog * 0.55, f.dir * -20, -34, 0, 0, 0.62, layout.frog * 0.16,
                  PlayColor.light(f.color))
        }
        squash(f, -0.4)
    }

    /// The tongue tip runs from candy to candy without going back to the mouth, then snaps home.
    private func tongue(_ f: FrogView, _ dt: CGFloat) {
        let n = now
        let m = mouth(f)
        var found = -1
        for i in 0..<licks.count where licks[i].frog === f && n >= licks[i].t0 - 0.001 {
            found = i
            break
        }
        if found >= 0 {
            let lick = licks[found]
            if f.tip == nil { f.tip = TongueTip(x: m.x, y: m.y, cx: m.x, cy: m.y, vx: 0, vy: 0, hasControl: true) }
            if f.currentLick != lick.id, let tip = f.tip {
                f.currentLick = lick.id
                f.sx = tip.x
                f.sy = tip.y
            }
            let row = cols.indices.contains(lick.column) ? max(0, cols[lick.column].firstIndex(where: { $0 === lick.cell }) ?? 0) : 0
            let off = lick.cell.off
            let p = cellXY(lick.column, CGFloat(row) + min(off, 2))
            let t = easeOut(clamp((n - lick.t0) / max(0.001, lick.t1 - lick.t0), 0, 1))
            f.tip?.x = lerp(f.sx, p.x, t)
            let arc: CGFloat = f.sy < m.y - 30 ? 1 : 0
            let lift: CGFloat = sin(t * .pi) * layout.cell * 0.8 * arc
            f.tip?.y = lerp(f.sy, p.y + layout.cell * 0.2, t) + lift
            f.backAt = -1
            if f.expression != .full { f.expression = .open }
        } else if let tip = f.tip {
            let wait = f.left > 0 && n - f.lastLickAt < 0.09 && nextTick - n < 0.09
            if !wait {
                if f.backAt < 0 {
                    f.backAt = n
                    f.sx = tip.x
                    f.sy = tip.y
                }
                let u = clamp((n - f.backAt) / FrogTiming.tongueRetract, 0, 1)
                let v = easeIn(u)
                f.tip?.x = lerp(f.sx, m.x, v)
                f.tip?.y = lerp(f.sy, m.y, v)
                if u >= 1 {
                    f.tip = nil
                    f.currentLick = -1
                    f.backAt = -1
                    if f.told > f.left {
                        host?.sceneFrogAte(color: f.color, count: f.told - f.left, freePads: FrogEngine.freePads(definition, state))
                        f.told = f.left
                    }
                    squash(f, 0.22)
                    if f.expression == .open { f.expression = f.rides.isEmpty ? .idle : .open }
                    host?.scenePlay(.tongueBack, volume: 1)
                }
            }
        } else if f.expression == .open && f.rides.isEmpty {
            f.expression = .idle
        }
        if var k = f.tip {
            let tx = lerp(m.x, k.x, 0.20)
            let ty = lerp(m.y, k.y, 0.84)
            if !k.hasControl {
                k.cx = tx
                k.cy = ty
                k.vx = 0
                k.vy = 0
                k.hasControl = true
            }
            let steps = max(1, Int((dt / FrogTiming.springStep).rounded(.up)))
            let h = dt / CGFloat(steps)
            for _ in 0..<steps {
                k.vx += ((tx - k.cx) * FrogTiming.tongueSpring - k.vx * FrogTiming.tongueDamping) * h
                k.vy += ((ty - k.cy) * FrogTiming.tongueSpring - k.vy * FrogTiming.tongueDamping) * h
                k.cx += k.vx * h
                k.cy += k.vy * h
            }
            f.tip = k
        }
    }

    // MARK: Candy Rain

    /// `addWave` in play.js. `next` and `nextState` come from CandyRainModel.addWave for the board as it is now:
    /// the candies that are left with the new picture on top, and the new frogs behind the waiting ones.
    func appendWave(_ next: LevelDefinition, _ nextState: BoardState, text: String) {
        guard mode == .endless, next.cells.count == cols.count, next.lines.count == lines.count else { return }
        for x in cols.indices {
            let kept = cols[x].filter { !$0.isClaimed }.count
            for (k, candy) in next.cells[x].dropFirst(kept).enumerated() {
                let cell = CandyCell(candy, size: layout.cell)
                cell.off = 14 + CGFloat(k) * 0.3
                cell.vy = 0
                world.addChild(cell.node)
                if candy.isFree { specials.append(cell) }
                cols[x].append(cell)
            }
        }
        for q in lines.indices {
            for frog in next.lines[q].dropFirst(lines[q].count) {
                let view = FrogView(frog, frogSize: layout.frog, fontName: numberFontName)
                world.addChild(view.root)
                if frog.sleep > 0 { addSleepParts(view) }
                let p = layout.slot(q, lines[q].count)
                view.x = p.x
                view.y = p.y + 40
                view.s = p.s
                view.a = 0
                lines[q].append(view)
            }
        }
        definition = next
        state = nextState
        version += 1
        stuckAt = -1
        isWaveAsked = false
        warmUp()
        pop(text, layout.width / 2, layout.topY + 90, PlayColor.combo[1], 38, big: true)
        host?.scenePlay(.unlock, volume: 1)
        host?.sceneLayoutChanged()
    }

    private func checkEnd() {
        if winAt >= 0 {
            // The shell waits the 0.85 s of confetti itself (LFPlayView.finishWin), so the win is reported at once.
            winAt = -1
            host?.sceneDidWin(stats)
            return
        }
        if isOver && failAt < 0 { return }
        if failAt >= 0 {
            failAt = -1
            host?.sceneDidFail(stats, share: Double(state.eaten) / Double(max(1, definition.total)),
                               left: definition.total - state.eaten)
            return
        }
        if isOver || now < 0.6 || !licks.isEmpty || isInFlight || freeLickAt >= 0 { return }
        // The next picture comes while the frogs still eat (same place as in play.js, before the settled check).
        if mode == .endless && !isWaveAsked && state.eaten >= definition.total - definition.width * 5 {
            isWaveAsked = true
            host?.sceneNeedsWave()
        }
        if !isSettled {
            stuckAt = -1
            return
        }
        if state.eaten >= definition.total && mode != .endless {
            if !leavers.isEmpty || padLeaving.contains(where: { $0 != nil }) { return }
            isOver = true
            setSelect(false)
            winAt = now
            confetti()
            host?.scenePlay(.win, volume: 1)
            host?.sceneHaptic(.success)
            return
        }
        if FrogEngine.status(definition, state) == .lose {
            if stuckAt < 0 {
                stuckAt = now
                for f in padFrog {
                    guard let f = f else { continue }
                    f.expression = .worry
                    squash(f, 0.3)
                }
                host?.scenePlay(.ribbitLow, volume: 1)
                host?.sceneHaptic(.error)
                shake = isCalm ? 0 : 6
            }
            if now - stuckAt > FrogTiming.stuckToFail {
                isOver = true
                setSelect(false)
                failAt = now
            }
        } else {
            let free = FrogEngine.freePads(definition, state)
            for f in padFrog {
                guard let f = f, f.phase == .pad, f.tip == nil else { continue }
                f.expression = free <= 1 && f.waited > 0.7 ? .worry : .idle
            }
            if free == 1 && !isWarned {
                isWarned = true
                danger = 1
            }
            if free > 1 { isWarned = false }
        }
    }

    // MARK: Effects

    private func spawn(_ kind: Particle.Kind, _ x: CGFloat, _ y: CGFloat, _ vx: CGFloat, _ vy: CGFloat, _ g: CGFloat,
                       _ t: CGFloat, _ life: CGFloat, _ s: CGFloat, _ color: UIColor, r: CGFloat = 0, vr: CGFloat = 0) {
        guard !particles.isEmpty else { return }
        for _ in 0..<particles.count {
            particleCursor = (particleCursor + 1) % particles.count
            let p = particles[particleCursor]
            if p.isAlive { continue }
            p.kind = kind
            p.x = x
            p.y = y
            p.vx = vx
            p.vy = vy
            p.g = g
            p.t = t
            p.life = life
            p.s = s
            p.r = r
            p.vr = vr
            p.isAlive = true
            let art = PlayArt.shared
            switch kind {
            case .shard, .ice, .confetti: p.node.texture = art.shard
            case .star, .spark: p.node.texture = art.star
            case .drop: p.node.texture = art.drop
            case .ring: p.node.texture = art.ring
            case .flash: p.node.texture = art.dot
            case .burp: p.node.texture = art.burp
            }
            p.node.color = color
            p.node.colorBlendFactor = 1
            p.node.zPosition = kind == .ring ? 9 : 40
            p.node.isHidden = true
            return
        }
    }

    private var aliveParticles: Int {
        var count = 0
        for p in particles where p.isAlive { count += 1 }
        return count
    }

    private func burst(_ x: CGFloat, _ y: CGFloat, _ kind: Particle.Kind, _ color: UIColor, _ count: Int, _ second: UIColor? = nil) {
        let n = isCalm ? (count + 1) / 2 : count
        if aliveParticles > 250 { return }
        for i in 0..<n {
            var a = CGFloat.random(in: 0..<(2 * .pi))
            let v = 60 + CGFloat.random(in: 0..<150)
            if kind == .drop { a = -.pi * (0.15 + CGFloat.random(in: 0..<0.7)) }
            let c = i % 3 == 0 ? (second ?? color) : color
            spawn(kind, x, y, cos(a) * v, sin(a) * v - (kind == .drop ? 40 : 30), kind == .spark ? 60 : 620, 0,
                  0.34 + CGFloat.random(in: 0..<0.3), (kind == .star ? 6 : 3) + CGFloat.random(in: 0..<4), c,
                  r: CGFloat.random(in: 0..<6), vr: CGFloat.random(in: -7..<7))
        }
    }

    private func rings(_ x: CGFloat, _ y: CGFloat, _ count: Int) {
        for i in 0..<count {
            spawn(.ring, x, y, 0, 0, 0, -CGFloat(i) * 0.11, FrogTiming.ring, layout.frog * (0.55 + CGFloat(i) * 0.12), .white)
        }
    }

    private func confetti() {
        let count = isCalm ? 40 : 90
        for i in 0..<count {
            let color = PlayColor.base((i * 5) % 12)
            spawn(.confetti, CGFloat.random(in: 0...layout.width), -CGFloat.random(in: 10...160), CGFloat.random(in: -60...60),
                  CGFloat.random(in: 80...260), 380, 0, 1.4 + CGFloat.random(in: 0...0.6), 7 + CGFloat.random(in: 0...5), color,
                  r: CGFloat.random(in: 0...6), vr: CGFloat.random(in: -9...9))
        }
    }

    private func pop(_ text: String, _ x: CGFloat, _ y: CGFloat, _ color: UIColor, _ size: CGFloat, big: Bool) {
        // R01-02: a new combo word replaces the old one, they never lie on top of each other.
        if big {
            for old in pops where old.isAlive && old.isBig {
                old.isAlive = false
                old.label.isHidden = true
            }
        }
        guard let pop = pops.first(where: { !$0.isAlive }) ?? pops.first else { return }
        pop.t = 0
        pop.life = big ? FrogTiming.comboWord : 0.8
        pop.x = x
        pop.y = y
        pop.z = size
        pop.isBig = big
        pop.isAlive = true
        pop.label.set(text, fill: color)
        pop.label.isHidden = false
    }

    // MARK: Drawing

    private func render() {
        let n = now
        let art = PlayArt.shared
        let sh = isCalm ? 0 : shake
        world.position = sh > 0.3 ? CGPoint(x: CGFloat.random(in: -0.5...0.5) * sh, y: CGFloat.random(in: -0.5...0.5) * sh) : .zero
        let pulse = 0.5 + 0.5 * sin(n / 0.42)

        // Candies.
        let z = layout.cell
        for x in 0..<cols.count {
            let cx = layout.pictureLeft + (CGFloat(x) + 0.5) * z
            for (i, c) in cols[x].enumerated() {
                let y = layout.baseY - (CGFloat(i) + 0.5 + c.off) * z
                if y != c.drawnY {
                    c.drawnY = y
                    c.node.position = CGPoint(x: cx, y: Y(y))
                }
                // The scale only creeps towards 1: the last bit is not visible.
                if abs(c.scale - 1) < 0.002 { c.scale = 1 }
                if c.scale != c.drawnScale {
                    c.drawnScale = c.scale
                    c.node.setScale(c.scale)
                }
            }
        }
        for c in specials where c.node.parent != nil {
            let t = (n / 0.9 + c.node.position.x * 0.01).truncatingRemainder(dividingBy: 2)
            c.spark?.alpha = t < 1 ? sin(t * .pi) * 0.9 : 0
        }
        glow.alpha = 0.42 + pulse * 0.2

        // Lanes: chain, "+n".
        for (q, line) in lines.enumerated() where q < morePills.count {
            let more = line.count - 3
            morePills[q].isHidden = more <= 0
            if more > 0 { moreLabels[q].set("+\(more)") }
        }
        if definition.lock >= 0 {
            var a: CGFloat = 0
            if state.isLocked { a = 1 } else if n - unlockAt < 0.5 { a = 1 - (n - unlockAt) / 0.5 }
            chain.isHidden = a <= 0
            lockSprite.isHidden = a <= 0
            if a > 0, layout.laneX.indices.contains(definition.lock) {
                let rect = layout.laneRect(definition.lock)
                chain.alpha = a
                lockSprite.alpha = a
                let side = 46 * (2 - a)
                lockSprite.size = CGSize(width: side, height: side)
                lockSprite.position = CGPoint(x: rect.midX, y: Y(rect.minY + rect.height * 0.46))
            }
        }

        // Pads.
        let free = FrogEngine.freePads(definition, state)
        let count = state.padCount
        for i in 0..<FrogEngine.maxPads {
            let pad = padNodes[i]
            guard i < count else {
                pad.isHidden = true
                padRings[i].isHidden = true
                padGlows[i].isHidden = true
                continue
            }
            pad.isHidden = false
            let bob = padBob[i] * 0.25
            let age = padBorn[i] >= 0 ? clamp((n - padBorn[i]) / 0.42, 0, 1) : 1
            let side = layout.padGap * 1.13 * (age < 1 ? easeBack(age) : 1)
            let idle = isCalm ? 0 : sin(n / 0.9 + CGFloat(i) * 1.3) * 1.1
            let py = layout.padYs[i]
            pad.texture = i >= definition.pads ? art.sprite("pad_gold") : art.sprite("pad")
            pad.size = CGSize(width: side, height: side)
            pad.position = CGPoint(x: padX[i], y: Y(py + bob + idle))
            let glowOn = isSelecting && padFrog[i]?.phase == .pad
            padGlows[i].isHidden = !glowOn
            if glowOn {
                padGlows[i].alpha = 0.35 + pulse * 0.35
                padGlows[i].position = CGPoint(x: padX[i], y: Y(py))
            }
            let lastFree = free <= 1 && padFrog[i] == nil && FrogEngine.isUsable(definition, state, pad: i)
            let warn = danger > 0 && padFrog[i] != nil
            padRings[i].isHidden = !(lastFree || warn)
            if lastFree || warn {
                padRings[i].strokeColor = lastFree ? PlayColor.yellowRing : PlayColor.redRing
                padRings[i].alpha = lastFree ? 0.45 + pulse * 0.4 : danger * 0.8
                padRings[i].position = CGPoint(x: padX[i], y: Y(py + 1 + idle))
            }
        }
        let snailPad = definition.pads - 1
        if state.hasSnail && snailPad >= 0 {
            let idle = isCalm ? 0 : sin(n / 0.9 + CGFloat(snailPad) * 1.3) * 1.1
            snail.isHidden = false
            snail.position = CGPoint(x: padX[snailPad], y: Y(layout.padYs[snailPad] + 6 + idle))
            snailBadge.isHidden = false
            snailBadge.position = CGPoint(x: padX[snailPad] - layout.frog * 0.30, y: Y(layout.padYs[snailPad] - layout.frog * 0.62))
            snailLabel?.set("\(max(0, definition.snail - state.eaten))")
        } else if let out = snailOut {
            let u = out.t / 1.5
            snail.isHidden = false
            snail.position = CGPoint(x: out.x + easeIn(u) * layout.width * 0.5, y: Y(out.y + 6))
            snailBadge.isHidden = true
        } else {
            snail.isHidden = true
            snailBadge.isHidden = true
        }

        // Frogs in lines, back to front.
        for (q, line) in lines.enumerated() {
            for (i, f) in line.enumerated() {
                if i > 4 {
                    f.root.isHidden = true
                    continue
                }
                f.isAsleep = i == 0 ? state.sleep.indices.contains(q) && state.sleep[q] > 0 : f.frog.sleep > 0
                if i > 0 { f.expression = .idle } else if f.expression == .happy && f.phase == .queue { f.expression = .idle }
                draw(f, z: 10 + CGFloat(4 - i))
                if let badge = f.badge {
                    let show = f.isAsleep && f.a > 0.5
                    badge.isHidden = !show
                    if show {
                        badge.size = CGSize(width: 26, height: 26)
                        badge.setScale(f.s)
                        badge.position = CGPoint(x: -layout.frog * f.s * 0.36, y: layout.frog * f.s * 0.78)
                        f.badgeLabel?.set("\(i == 0 ? state.sleep[q] : f.frog.sleep)")
                    }
                }
                drawQueued(f)
            }
        }
        drawLinks()
        if let q = hintLine, lines.indices.contains(q), let f = lines[q].first {
            pointAt(f, PlayColor.yellowRing)
        } else if let q = guideLine, lines.indices.contains(q), let f = lines[q].first {
            pointAt(f, .white)
        } else {
            pointerRing.isHidden = true
            pointerArrow.isHidden = true
        }

        // Frogs on pads, tongues above them, then leaving and hopping frogs.
        for i in 0..<FrogEngine.maxPads {
            if let f = padLeaving[i] { draw(f, z: 20) }
            if let f = padFrog[i] {
                if f.phase == .pad { draw(f, z: 20) } else { draw(f, z: 36) }
            }
        }
        for i in 0..<FrogEngine.maxPads {
            if let f = padLeaving[i] { drawTongue(f) }
            if let f = padFrog[i] { drawTongue(f) }
        }
        for f in leavers { draw(f, z: 34) }

        // Particles and words.
        for p in particles where p.isAlive {
            guard p.t >= 0 else {
                p.node.isHidden = true
                continue
            }
            p.node.isHidden = false
            let u = clamp(p.t / max(0.001, p.life), 0, 1)
            p.node.position = CGPoint(x: p.x, y: Y(p.y))
            switch p.kind {
            case .ring:
                let e = easeOut(u)
                let w = p.s * (0.5 + e * 0.9) * 2
                p.node.size = CGSize(width: w, height: w * 0.42)
                p.node.alpha = (1 - u) * 0.75
                p.node.zRotation = 0
            case .flash:
                let w = p.s * (0.5 + u * 0.7) * 2
                p.node.size = CGSize(width: w, height: w)
                p.node.alpha = (1 - u) * 0.85
            case .burp:
                let w = p.s * (0.9 + u * 1.4) * 2
                p.node.size = CGSize(width: w, height: w)
                p.node.alpha = (1 - u) * 0.9
            case .drop:
                p.node.size = CGSize(width: p.s, height: p.s * 1.4)
                p.node.alpha = u > 0.6 ? (1 - u) / 0.4 : 1
                p.node.zRotation = 0
            case .star, .spark:
                p.node.size = CGSize(width: p.s * 2, height: p.s * 2)
                p.node.alpha = u > 0.6 ? (1 - u) / 0.4 : 1
                p.node.zRotation = -p.r
            case .shard, .ice:
                p.node.size = CGSize(width: p.s, height: p.s)
                p.node.alpha = u > 0.6 ? (1 - u) / 0.4 : 1
                p.node.zRotation = -p.r
            case .confetti:
                p.node.size = CGSize(width: p.s, height: p.s * 0.6)
                p.node.alpha = u > 0.8 ? (1 - u) / 0.2 : 1
                p.node.zRotation = -p.r
            }
        }
        for pop in pops where pop.isAlive {
            let t = pop.t / pop.life
            let size = pop.z * (t < 0.18 ? easeBack(t / 0.18) : 1)
            let y = pop.y - (pop.isBig ? 14 : 34) * easeOut(t)
            pop.label.alpha = t > 0.7 ? (1 - t) / 0.3 : 1
            pop.label.position = CGPoint(x: pop.x, y: Y(y))
            pop.label.setScale(max(0.01, size / 44))
            pop.label.zRotation = pop.isBig ? 0.05 : 0
        }
    }

    private func draw(_ f: FrogView, z: CGFloat) {
        guard f.a > 0.02 else {
            f.root.isHidden = true
            return
        }
        f.root.isHidden = false
        let art = PlayArt.shared
        let n = now
        let br: CGFloat = isCalm ? 0 : sin(n / 0.62 + f.seed) * 0.012
        let sx = 1 + f.sq * 0.9 + f.full * 0.07 - f.stretch * 0.5 + br * -0.6
        let sy = 1 - f.sq * 0.9 + f.stretch + br
        let since = n - f.shakeAt
        let sh: CGFloat = since < 0.32 ? sin(since / 0.022) * 4 * (1 - since / 0.32) : 0
        let hidden = f.frog.isMystery && f.reveal < 0.5 && f.phase == .queue
        let face: SKTexture
        if hidden {
            face = art.sprite("sack")
        } else if f.isAsleep {
            face = art.frog(f.color, .happy)
        } else {
            switch f.expression {
            case .idle:
                if !f.rides.isEmpty { face = art.frog(f.color, .open) } else {
                    face = art.frog(f.color, f.blinkFor > 0 ? .blink : .idle)
                }
            case .open: face = art.frog(f.color, .open)
            case .happy, .full: face = art.frog(f.color, .happy)
            case .worry: face = art.frog(f.color, .worry)
            }
        }
        f.setFace(face)
        f.root.position = CGPoint(x: f.x + sh, y: Y(f.y))
        f.root.alpha = clamp(f.a, 0, 1)
        f.root.zPosition = z
        f.shadow.isHidden = !(f.phase == .queue || f.phase == .pad)
        f.shadow.setScale(f.s)
        f.body.zRotation = -f.rot
        f.body.xScale = sx * f.s
        f.body.yScale = sy * f.s
        f.sprite.setScale(hidden ? 0.93 : 1)
        let full = layout.frog * 1.3216
        // Hat (play.js drawFrog): behind the frog, on every frog that is not waiting in a line.
        let wearsHat = !hatName.isEmpty && !hidden && f.phase != .queue
        if wearsHat && f.hat == nil {
            let hat = SKSpriteNode(texture: art.sprite("hat_" + hatName))
            hat.anchorPoint = CGPoint(x: 0.5, y: 0.175)
            hat.zPosition = -0.1
            f.body.addChild(hat)
            f.hat = hat
        }
        if let hat = f.hat {
            hat.isHidden = !wearsHat
            if wearsHat {
                hat.size = CGSize(width: full * 0.70, height: full * 0.70)
                hat.position = CGPoint(x: 0, y: full * 0.725)
            }
        }
        if f.phase == .leave {
            f.number.isHidden = true
        } else if hidden {
            f.number.isHidden = false
            f.number.set("?")
            f.number.position = CGPoint(x: 0, y: full * 0.30)
            f.number.setScale(1.2)
        } else if f.n > 0 || f.phase == .queue {
            f.number.isHidden = false
            f.number.set("\(f.n)")
            let bounce: CGFloat = f.numberPop > 0 ? 1 + sin(f.numberPop * .pi) * 0.22 : 1
            f.number.position = CGPoint(x: 0, y: full * 0.235)
            f.number.setScale((f.n > 9 ? 0.86 : 1) * bounce)
        } else {
            f.number.isHidden = true
        }
        // Sleepy: three z rising.
        if !f.zzz.isEmpty {
            let show = f.isAsleep && !hidden
            let base = isCalm ? 0.3 : n * 0.5
            for (i, label) in f.zzz.enumerated() {
                label.isHidden = !show
                guard show else { continue }
                let t = (base + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
                let S = full * f.s
                label.alpha = 1 - t
                label.position = CGPoint(x: S * 0.26 + t * 12, y: S * 0.72 + t * 24)
                label.setScale((10 + t * 8) / 14)
            }
        }
    }

    private func drawQueued(_ f: FrogView) {
        if f.isQueued {
            if f.queuedDot == nil {
                let dot = SKSpriteNode(texture: PlayArt.shared.badgeYellow)
                dot.size = CGSize(width: 20, height: 20)
                dot.zPosition = 0.8
                f.root.addChild(dot)
                f.queuedDot = dot
            }
            f.queuedDot?.isHidden = false
            f.queuedDot?.position = CGPoint(x: layout.frog * 0.34, y: layout.frog * 0.82)
        } else {
            f.queuedDot?.isHidden = true
        }
    }

    private func pointAt(_ f: FrogView, _ color: UIColor) {
        let t = (now / 0.7).truncatingRemainder(dividingBy: 1)
        pointerRing.isHidden = false
        pointerArrow.isHidden = false
        pointerRing.strokeColor = color
        pointerRing.alpha = 1 - t
        pointerRing.setScale((0.45 + t * 0.28) / 0.45)
        pointerRing.position = CGPoint(x: f.x, y: Y(f.y - layout.frog * 0.38))
        let y = f.y - layout.frog * f.s * 1.18 - abs(sin(now / 0.26)) * 9
        pointerArrow.position = CGPoint(x: f.x, y: Y(y))
    }

    private func drawLinks() {
        guard !linkShapes.isEmpty else { return }
        pairSeen.removeAll(keepingCapacity: true)
        for line in lines {
            for f in line.prefix(3) where f.frog.pair > 0 && f.a > 0.4 { pairSeen.append((f.frog.pair, f)) }
        }
        var used = 0
        var hearts = 0
        var done = 0
        for (k, entry) in pairSeen.enumerated() {
            if done & (1 << min(k, 30)) != 0 { continue }
            var partner: FrogView?
            for j in (k + 1)..<max(k + 1, pairSeen.count) where pairSeen[j].pair == entry.pair {
                partner = pairSeen[j].frog
                done |= 1 << min(j, 30)
                break
            }
            let a = entry.frog
            if let b = partner, used < linkShapes.count {
                let x0 = a.x + layout.frog * a.s * 0.36, x1 = b.x - layout.frog * b.s * 0.36
                let y0 = a.y - layout.frog * a.s * 0.30, y1 = b.y - layout.frog * b.s * 0.30
                let path = CGMutablePath()
                path.move(to: CGPoint(x: x0, y: Y(y0)))
                path.addQuadCurve(to: CGPoint(x: x1, y: Y(y1)), control: CGPoint(x: (x0 + x1) / 2, y: Y(max(y0, y1) + 13)))
                for shape in linkShapes[used] {
                    shape.path = path
                    shape.isHidden = false
                }
                used += 1
                if hearts < linkHearts.count {
                    linkHearts[hearts].isHidden = false
                    linkHearts[hearts].size = CGSize(width: 34, height: 34)
                    linkHearts[hearts].position = CGPoint(x: (x0 + x1) / 2, y: Y((y0 + y1) / 2 + 6))
                    hearts += 1
                }
            } else if hearts < linkHearts.count {
                linkHearts[hearts].isHidden = false
                linkHearts[hearts].size = CGSize(width: 27, height: 27)
                linkHearts[hearts].position = CGPoint(x: a.x + layout.frog * a.s * 0.30, y: Y(a.y - layout.frog * a.s * 0.80))
                hearts += 1
            }
        }
        for k in used..<linkShapes.count { for shape in linkShapes[k] { shape.isHidden = true } }
        for k in hearts..<linkHearts.count { linkHearts[k].isHidden = true }
    }

    private func drawTongue(_ f: FrogView) {
        guard let tongue = f.tongue else { return }
        guard let k = f.tip, k.hasControl, f.phase != .leave else {
            tongue.hide()
            return
        }
        let m = mouth(f)
        let w = layout.frog * (f.isBig ? 0.19 : 0.135)
        let steps = TongueNode.steps
        var px = [CGFloat](repeating: 0, count: steps + 1)
        var py = [CGFloat](repeating: 0, count: steps + 1)
        for i in 0...steps {
            let u = CGFloat(i) / CGFloat(steps)
            let a = (1 - u) * (1 - u), b = 2 * u * (1 - u), c = u * u
            px[i] = a * m.x + b * k.cx + c * k.x
            py[i] = a * m.y + b * k.cy + c * k.y
        }
        func radius(_ u: CGFloat) -> CGFloat {
            var r = w * (0.62 - 0.20 * u + (u > 0.9 ? (u - 0.9) * 2.6 : 0))
            for ride in f.rides {
                let b = 1 - clamp((now - ride.t0) / ride.duration, 0, 1)
                let q = (u - b) / 0.10
                r += w * 0.34 * exp(-q * q)
            }
            return r
        }
        for i in 0...steps {
            let j = min(steps, i + 1), o = max(0, i - 1)
            let dx = px[j] - px[o], dy = py[j] - py[o]
            let l = max(0.0001, (dx * dx + dy * dy).squareRoot())
            let r = radius(CGFloat(i) / CGFloat(steps)) + TongueNode.edge
            let left = CGPoint(x: px[i] - dy / l * r, y: Y(py[i] + dx / l * r))
            let rightPoint = CGPoint(x: px[i] + dy / l * r, y: Y(py[i] - dx / l * r))
            tongue.bend(row: i, left: left, right: rightPoint)
        }
        tongue.show()
        // The dark round end in the mouth.
        let end = (radius(0) + TongueNode.edge) * 2
        tongue.root.size = CGSize(width: end, height: end * 0.5)
        tongue.root.position = CGPoint(x: m.x, y: Y(m.y))
        tongue.tip.size = CGSize(width: w * 1.64 * 64 / 58, height: w * 1.64 * 64 / 58)
        tongue.tip.position = CGPoint(x: k.x, y: Y(k.y))
        // Candies riding down the tongue.
        for (index, node) in tongue.rides.enumerated() {
            guard index < f.rides.count else {
                node.isHidden = true
                continue
            }
            let ride = f.rides[index]
            let u = 1 - clamp((now - ride.t0) / ride.duration, 0, 1)
            let i0 = min(steps - 1, Int(u * CGFloat(steps)))
            let fr = u * CGFloat(steps) - CGFloat(i0)
            let x = lerp(px[i0], px[i0 + 1], fr), y = lerp(py[i0], py[i0 + 1], fr)
            let code = ride.code >= 32 ? ride.code : ride.code & ~Candy.ice
            node.texture = PlayArt.shared.candy(Candy(code: code))
            let side = layout.cell * lerp(0.62, 1.02, u)
            node.size = CGSize(width: side, height: side)
            node.position = CGPoint(x: x, y: Y(y))
            node.isHidden = false
        }
    }
}
