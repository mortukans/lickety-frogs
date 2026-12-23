import SpriteKit
import UIKit

/// The small life in front of the pond and behind the candy: petals, sprinkles, spores, bubbles, fireflies and stars.
/// The paths are those of `drawAmb` in the prototype's app.js. At most 14 pieces, still and hidden with Calm motion.
@MainActor
final class Ambient {
    private struct Mote {
        let node: SKSpriteNode
        let x: CGFloat, y: CGFloat, s: CGFloat, p: CGFloat
    }

    static let most = 14
    let root = SKNode()
    private var motes: [Mote] = []
    private var world = 0

    init() {
        root.zPosition = -10
    }

    func set(world: Int) {
        guard world != self.world else { return }
        self.world = world
        root.removeAllChildren()
        let texture = Ambient.texture(world)
        motes = (0..<Ambient.most).map { index in
            let node = SKSpriteNode(texture: texture)
            node.color = Ambient.color(world, index)
            node.colorBlendFactor = 1
            root.addChild(node)
            return Mote(node: node, x: .random(in: 0...1), y: .random(in: 0...1), s: .random(in: 0...1), p: .random(in: 0...6))
        }
    }

    /// `size`: the scene, y up. `time`: any steady clock in seconds.
    func update(time a: CGFloat, size: CGSize, isCalm: Bool) {
        root.isHidden = isCalm
        guard !isCalm, size.height > 1 else { return }
        for m in motes {
            let x = (m.x + sin(a * 0.2 + m.p) * 0.04) * size.width
            var y: CGFloat
            if world == 3 || world == 5 {
                // Spores and fireflies glow on the spot.
                y = (0.2 + m.y * 0.7 + sin(a * 0.35 + m.p * 2) * 0.03) * size.height
                let side = (2 + m.s * 2.4) * 9
                m.node.size = CGSize(width: side, height: side)
                m.node.alpha = 0.35 + 0.65 * abs(sin(a * 1.1 + m.p))
            } else {
                let way: CGFloat = world == 4 ? -1 : 1
                y = (m.y + way * a * (0.012 + m.s * 0.014)).truncatingRemainder(dividingBy: 1)
                if y < 0 { y += 1 }
                y *= size.height
                let z = 4 + m.s * 5
                switch world {
                case 2: m.node.size = CGSize(width: z * 1.6, height: z * 0.56)
                case 4: m.node.size = CGSize(width: z * 1.6, height: z * 1.6)
                case 6: m.node.size = CGSize(width: z * 2, height: z * 2)
                default: m.node.size = CGSize(width: z * 2, height: z)
                }
                m.node.zRotation = -(a * 0.6 + m.p)
                m.node.alpha = 0.55 + m.s * 0.35
            }
            m.node.position = CGPoint(x: x, y: size.height - y)
        }
    }

    // MARK: Looks

    private static func color(_ world: Int, _ index: Int) -> UIColor {
        switch world {
        case 2: return PlayColor.hex(["#ff5fa0", "#ffd23a", "#35d6c0", "#8b5cf0"][index % 4])
        case 3: return PlayColor.hex("#ffd65a")
        case 5: return PlayColor.hex("#ceff6e")
        case 4, 6: return .white
        default: return PlayColor.hex(index % 2 == 1 ? "#ffd6ea" : "#fff3b8")
        }
    }

    private static func texture(_ world: Int) -> SKTexture {
        let side: CGFloat = 32
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let g = context.cgContext
            let box = CGRect(x: 0, y: 0, width: side, height: side)
            switch world {
            case 3, 5:
                let colors = [UIColor(white: 1, alpha: 1).cgColor, UIColor(white: 1, alpha: 0.4).cgColor, UIColor(white: 1, alpha: 0).cgColor]
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.3, 1]) {
                    let middle = CGPoint(x: side / 2, y: side / 2)
                    g.drawRadialGradient(gradient, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: side / 2, options: [])
                }
            case 4:
                g.setFillColor(UIColor(white: 1, alpha: 0.22).cgColor)
                g.fillEllipse(in: box.insetBy(dx: 2, dy: 2))
                g.setStrokeColor(UIColor(white: 1, alpha: 0.8).cgColor)
                g.setLineWidth(3)
                g.strokeEllipse(in: box.insetBy(dx: 2, dy: 2))
            case 6:
                g.setFillColor(UIColor.white.cgColor)
                for k in 0..<8 {
                    let r = (k % 2 == 1 ? 0.28 : 1) * side / 2, angle = CGFloat(k) * .pi / 4
                    let point = CGPoint(x: side / 2 + cos(angle) * r, y: side / 2 + sin(angle) * r)
                    if k == 0 { g.move(to: point) } else { g.addLine(to: point) }
                }
                g.closePath()
                g.fillPath()
            default:
                g.setFillColor(UIColor.white.cgColor)
                g.fillEllipse(in: box)
            }
        }
        return SKTexture(image: image)
    }
}
