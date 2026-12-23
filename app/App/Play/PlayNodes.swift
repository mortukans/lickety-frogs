import SpriteKit
import UIKit

/// White text with a dark edge (`text()` in play.js): a fat dark copy behind a plain white one.
@MainActor
final class OutlinedLabel: SKNode {
    private let back: SKLabelNode
    private let front: SKLabelNode
    private(set) var text = ""
    private var fontName: String
    private var size: CGFloat
    private var edgeWidth: CGFloat
    private var fill: UIColor
    private var edge: UIColor

    init(fontName: String?, size: CGFloat, fill: UIColor = .white, edge: UIColor, edgeShare: CGFloat = 0.24) {
        self.fontName = fontName ?? "AvenirNext-Heavy"
        self.size = size
        self.fill = fill
        self.edge = edge
        edgeWidth = edgeShare
        back = SKLabelNode()
        front = SKLabelNode()
        super.init()
        for label in [back, front] {
            label.verticalAlignmentMode = .center
            label.horizontalAlignmentMode = .center
            addChild(label)
        }
        back.zPosition = 0
        front.zPosition = 0.01
    }

    required init?(coder aDecoder: NSCoder) { return nil }

    func set(_ value: String) {
        guard value != text else { return }
        text = value
        let font = UIFont(name: fontName, size: size) ?? UIFont.systemFont(ofSize: size, weight: .black)
        // strokeWidth is a share of the font size in percent; the canvas line is centred, so half of it shows.
        back.attributedText = NSAttributedString(string: value, attributes: [
            .font: font, .foregroundColor: edge, .strokeColor: edge, .strokeWidth: -edgeWidth * 100
        ])
        front.attributedText = NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: fill])
    }

    func recolor(fill: UIColor) {
        self.fill = fill
        let old = text
        text = ""
        set(old)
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

/// The tongue of one frog: a filled curve with an edge, a light stripe, a sticky tip and the candies riding down.
@MainActor
final class TongueNode {
    let shape: SKShapeNode
    let stripe: SKShapeNode
    let tip: SKSpriteNode
    var rides: [SKSpriteNode] = []
    var isFree = true

    init(parent: SKNode) {
        shape = SKShapeNode()
        stripe = SKShapeNode()
        tip = SKSpriteNode(texture: PlayArt.shared.tip)
        shape.fillColor = PlayColor.tongue
        shape.strokeColor = PlayColor.tongueEdge
        shape.lineWidth = 3.4
        shape.lineJoin = .round
        shape.isAntialiased = true
        shape.zPosition = 30
        stripe.strokeColor = PlayColor.tongueStripe
        stripe.lineCap = .round
        stripe.lineJoin = .round
        stripe.fillColor = .clear
        stripe.zPosition = 30.1
        tip.zPosition = 30.2
        for node in [shape, stripe, tip] as [SKNode] {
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

    func hide() {
        shape.isHidden = true
        stripe.isHidden = true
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
