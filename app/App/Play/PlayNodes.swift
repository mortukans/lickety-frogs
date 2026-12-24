import CoreText
import SpriteKit
import UIKit

/// White text with a dark edge (`text()` in play.js): a fat dark copy behind a plain white one.
/// Every word is drawn once into a small picture and kept (`WordArt`). The belly numbers change with every candy, and
/// drawing two SKLabelNodes anew each time cost the phone whole frames.
@MainActor
final class OutlinedLabel: SKNode {
    private let sprite = SKSpriteNode(texture: nil)
    private(set) var text = ""
    private let look: WordArt.Look
    private var fill: UIColor

    init(fontName: String?, size: CGFloat, fill: UIColor = .white, edge: UIColor, edgeShare: CGFloat = 0.24) {
        look = WordArt.Look(font: fontName ?? "AvenirNext-Heavy", size: size, edge: edge, edgeShare: edgeShare)
        self.fill = fill
        super.init()
        addChild(sprite)
    }

    required init?(coder aDecoder: NSCoder) { return nil }

    func set(_ value: String) {
        guard value != text else { return }
        text = value
        show()
    }

    func set(_ value: String, fill: UIColor) {
        guard value != text || fill != self.fill else { return }
        text = value
        self.fill = fill
        show()
    }

    /// Draws words before they are needed.
    func warmUp(_ words: [String], fill: UIColor = .white) {
        SKTexture.preload(words.map { WordArt.texture($0, look, fill) }) {}
    }

    private func show() {
        guard !text.isEmpty else {
            sprite.isHidden = true
            return
        }
        let texture = WordArt.texture(text, look, fill)
        sprite.isHidden = false
        sprite.texture = texture
        sprite.size = texture.size()
    }
}

/// The pictures of all words and numbers on the play field.
@MainActor
enum WordArt {
    struct Look: Hashable {
        let font: String
        let size: CGFloat
        let edge: UIColor
        let edgeShare: CGFloat
    }

    private struct Key: Hashable {
        let text: String
        let look: Look
        let fill: UIColor
    }

    private static var textures: [Key: SKTexture] = [:]

    static func texture(_ text: String, _ look: Look, _ fill: UIColor) -> SKTexture {
        let key = Key(text: text, look: look, fill: fill)
        if let texture = textures[key] { return texture }
        // The rain score never comes here, so this only grows with words that repeat. A net all the same.
        if textures.count > 600 { textures.removeAll() }
        let texture = draw(text, look, fill)
        textures[key] = texture
        return texture
    }

    private static func draw(_ text: String, _ look: Look, _ fill: UIColor) -> SKTexture {
        let font = UIFont(name: look.font, size: look.size) ?? UIFont.systemFont(ofSize: look.size, weight: .black)
        // strokeWidth is a share of the font size in percent; the canvas line is centred, so half of it shows.
        // Core Text has its own names for the colours and wants CGColor.
        func line(_ color: UIColor, stroke: CGFloat?) -> CTLine {
            var looks: [NSAttributedString.Key: Any] = [
                .font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
            ]
            if let stroke = stroke {
                looks[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = color.cgColor
                looks[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = stroke
            }
            return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: looks))
        }
        let back = line(look.edge, stroke: -look.edgeShare * 100)
        let front = line(fill, stroke: nil)
        // Centred on the letters themselves, as SKLabelNode does with `.center`.
        let ink = CTLineGetBoundsWithOptions(front, .useGlyphPathBounds)
        guard ink.width > 0, ink.height > 0 else { return SKTexture() }
        let margin = look.size * look.edgeShare / 2 + 2
        let size = CGSize(width: ceil(ink.width + margin * 2), height: ceil(ink.height + margin * 2))
        return PlayArt.make(size) { g in
            g.textMatrix = .identity
            g.translateBy(x: 0, y: size.height)
            g.scaleBy(x: 1, y: -1)
            let start = CGPoint(x: size.width / 2 - ink.midX, y: size.height / 2 - ink.midY)
            g.setLineJoin(.round)
            for line in [back, front] {
                g.textPosition = start
                CTLineDraw(line, g)
            }
        }
    }
}

@MainActor
/// One candy of the picture. `off` is how many cells it still has to fall, as in play.js.
final class CandyCell {
    var candy: Candy
    var off: CGFloat = 0
    var vy: CGFloat = 0
    var isIced: Bool
    var isCracked = false
    var isClaimed = false
    var scale: CGFloat = 1
    var isIntro = false
    /// Where and how big the node was last drawn. A candy that lies still costs nothing.
    var drawnY: CGFloat = -.greatestFiniteMagnitude
    var drawnScale: CGFloat = 1
    let node: SKSpriteNode
    var ice: SKSpriteNode?
    var spark: SKSpriteNode?

    init(_ candy: Candy, size: CGFloat) {
        self.candy = candy
        isIced = candy.isIced
        node = SKSpriteNode(texture: PlayArt.shared.candy(candy))
        node.size = CGSize(width: size, height: size)
        node.zPosition = 2
        if isIced {
            let overlay = SKSpriteNode(texture: PlayArt.shared.iceWhole)
            overlay.size = node.size
            overlay.zPosition = 1
            node.addChild(overlay)
            ice = overlay
        }
        if candy.isFree {
            let star = SKSpriteNode(texture: PlayArt.shared.spark)
            star.size = CGSize(width: size * 0.7, height: size * 0.7)
            star.position = CGPoint(x: size * 0.22, y: size * 0.22)
            star.zPosition = 2
            star.alpha = 0
            node.addChild(star)
            spark = star
        }
    }

    func resize(_ size: CGFloat) {
        drawnY = -.greatestFiniteMagnitude
        node.size = CGSize(width: size, height: size)
        ice?.size = node.size
        spark?.size = CGSize(width: size * 0.7, height: size * 0.7)
        spark?.position = CGPoint(x: size * 0.22, y: size * 0.22)
    }

    func crack() {
        isCracked = true
        isIced = false
        if ice == nil {
            let overlay = SKSpriteNode(texture: PlayArt.shared.iceCracked)
            overlay.size = node.size
            overlay.zPosition = 1
            node.addChild(overlay)
            ice = overlay
        }
        ice?.texture = PlayArt.shared.iceCracked
    }
}

/// A candy that slides down a tongue.
struct Ride {
    var code: Int
    var t0: CGFloat
    var duration: CGFloat
}

/// The tongue tip and the spring in the middle of the tongue.
struct TongueTip {
    var x: CGFloat
    var y: CGFloat
    var cx: CGFloat = 0
    var cy: CGFloat = 0
    var vx: CGFloat = 0
    var vy: CGFloat = 0
    var hasControl = false
}

@MainActor
/// A frog and everything the prototype keeps for it (`mkFrog` in play.js), plus its nodes.
final class FrogView {
    enum Phase { case queue, hop, pad, leave }
    enum Expression { case idle, open, happy, worry, full }

    var frog: Frog
    var color: Int { return frog.color }
    /// Number on the belly: goes down when a candy arrives.
    var n: Int
    var shown: CGFloat
    /// Belly left after the licks the engine already made.
    var left: Int
    /// Belly left when VoiceOver was last told.
    var told: Int
    var phase: Phase = .queue
    var x: CGFloat = 0, y: CGFloat = 0, s: CGFloat = 1, a: CGFloat = 1
    var sq: CGFloat = 0, vs: CGFloat = 0, rot: CGFloat = 0, stretch: CGFloat = 0
    var expression: Expression = .idle
    var blinkIn: CGFloat
    var blinkFor: CGFloat = 0
    var full: CGFloat = 0
    var numberPop: CGFloat = 0
    var rides: [Ride] = []
    var tip: TongueTip?
    let seed: CGFloat
    var reveal: CGFloat
    var waited: CGFloat = 0
    var pad = -1
    var t0: CGFloat = 0, fx: CGFloat = 0, fy: CGFloat = 0, fs: CGFloat = 1
    var lt: CGFloat = 0, lx: CGFloat = 0, ly: CGFloat = 0, lx2: CGFloat = 0, ly2: CGFloat = 0, dir: CGFloat = 1
    var goAt: CGFloat = 0
    var shakeAt: CGFloat = -10
    var isQueued = false
    var isAsleep = false
    var isBig = false
    var lastLickAt: CGFloat = -10
    var currentLick = -1
    var sx: CGFloat = 0, sy: CGFloat = 0
    var backAt: CGFloat = -1
    var isGone = false
    var tongue: TongueNode?

    // Nodes.
    let root: SKNode
    let shadow: SKSpriteNode
    let body: SKNode
    let sprite: SKSpriteNode
    let number: OutlinedLabel
    var badge: SKSpriteNode?
    var badgeLabel: OutlinedLabel?
    var queuedDot: SKSpriteNode?
    var hat: SKSpriteNode?
    var zzz: [OutlinedLabel] = []
    private var lastFace: SKTexture?

    init(_ frog: Frog, frogSize: CGFloat, fontName: String?) {
        self.frog = frog
        n = frog.belly
        shown = CGFloat(frog.belly)
        left = frog.belly
        told = frog.belly
        blinkIn = 0.8 + CGFloat.random(in: 0...3)
        seed = CGFloat.random(in: 0...6)
        reveal = frog.isMystery ? 0 : 1
        root = SKNode()
        shadow = SKSpriteNode(texture: PlayArt.shared.shadow)
        body = SKNode()
        sprite = SKSpriteNode(texture: PlayArt.shared.frog(frog.color, .idle))
        number = OutlinedLabel(fontName: fontName, size: frogSize * 1.3216 * 0.25, edge: PlayColor.numberEdge, edgeShare: 0.25)
        root.addChild(shadow)
        root.addChild(body)
        body.addChild(sprite)
        body.addChild(number)
        shadow.zPosition = -0.5
        sprite.zPosition = 0
        number.zPosition = 0.3
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0.035)
        number.set("\(frog.belly)")
        resize(frogSize)
    }

    func resize(_ frogSize: CGFloat) {
        let full = frogSize * 1.3216
        sprite.size = CGSize(width: full, height: full)
        number.position = CGPoint(x: 0, y: full * 0.235)
        shadow.size = CGSize(width: full * 0.72, height: full * 0.17)
        shadow.position = CGPoint(x: 0, y: full * 0.03)
    }

    func setFace(_ texture: SKTexture) {
        if texture !== lastFace {
            sprite.texture = texture
            lastFace = texture
        }
    }
}

/// The tongue of one frog: a picture of a straight tongue (edge, pink, light stripe) that is bent along the curve by the
/// graphics chip, a sticky tip and the candies riding down. Before, two SKShapeNodes were built anew in every frame for
/// every tongue, which was the most expensive thing on the field.
@MainActor
final class TongueNode {
    static let steps = 18
    /// Width of the dark edge on each side, in points.
    static let edge: CGFloat = 1.7

    let strip: SKSpriteNode
    let root: SKSpriteNode
    let tip: SKSpriteNode
    var rides: [SKSpriteNode] = []
    var isFree = true

    private static let side: CGFloat = 100
    private static let flat: [SIMD2<Float>] = (0...steps).flatMap { row -> [SIMD2<Float>] in
        let v = Float(row) / Float(steps)
        return [SIMD2(0, v), SIMD2(1, v)]
    }
    private var bent = TongueNode.flat

    init(parent: SKNode) {
        let art = PlayArt.shared
        strip = SKSpriteNode(texture: art.tongue)
        root = SKSpriteNode(texture: art.dot)
        tip = SKSpriteNode(texture: art.tip)
        strip.size = CGSize(width: TongueNode.side, height: TongueNode.side)
        strip.anchorPoint = .zero
        strip.position = .zero
        strip.subdivisionLevels = 1
        strip.zPosition = 30
        root.color = PlayColor.tongueEdge
        root.colorBlendFactor = 1
        root.zPosition = 29.9
        tip.zPosition = 30.2
        for node in [strip, root, tip] {
            node.isHidden = true
            parent.addChild(node)
        }
        for _ in 0..<5 {
            let candy = SKSpriteNode(texture: nil)
            candy.zPosition = 30.3
            candy.isHidden = true
            parent.addChild(candy)
            rides.append(candy)
        }
    }

    /// Both sides of the tongue at `row` (0 = mouth), in the parent's points.
    func bend(row: Int, left: CGPoint, right: CGPoint) {
        let s = TongueNode.side
        bent[row * 2] = SIMD2(Float(left.x / s), Float(left.y / s))
        bent[row * 2 + 1] = SIMD2(Float(right.x / s), Float(right.y / s))
    }

    func show() {
        strip.warpGeometry = SKWarpGeometryGrid(columns: 1, rows: TongueNode.steps,
                                                sourcePositions: TongueNode.flat, destinationPositions: bent)
        strip.isHidden = false
        root.isHidden = false
        tip.isHidden = false
    }

    func hide() {
        guard !strip.isHidden else { return }
        strip.isHidden = true
        root.isHidden = true
        tip.isHidden = true
        for ride in rides { ride.isHidden = true }
    }
}

/// Shards, drops, stars, rings, flashes and burp bubbles, from a fixed pool (at most 260 alive).
@MainActor
final class Particle {
    enum Kind { case shard, star, spark, drop, ring, flash, burp, ice, confetti }
    var kind: Kind = .shard
    var x: CGFloat = 0, y: CGFloat = 0, vx: CGFloat = 0, vy: CGFloat = 0, g: CGFloat = 0
    var r: CGFloat = 0, vr: CGFloat = 0, t: CGFloat = 0, life: CGFloat = 0, s: CGFloat = 0
    var isAlive = false
    let node: SKSpriteNode

    init() {
        node = SKSpriteNode(texture: nil)
    }
}

/// Floating words: combo words and "+5".
@MainActor
final class Pop {
    var t: CGFloat = 0, life: CGFloat = 0, x: CGFloat = 0, y: CGFloat = 0, z: CGFloat = 0
    var isBig = false
    var isAlive = false
    let label: OutlinedLabel

    init(fontName: String?) {
        label = OutlinedLabel(fontName: fontName, size: 44, edge: PlayColor.popEdge, edgeShare: 0.26)
        label.zPosition = 50
        label.isHidden = true
    }
}
