import SpriteKit
import UIKit

/// Colours of the play field, the same as HEX / LITE in play.js.
enum PlayColor {
    static let base: [UIColor] = ["#f0203c", "#ff7a12", "#ffc81a", "#20b84a", "#2cc3f4", "#2454ee", "#8b3df0", "#ff78bb",
                                  "#8a4a24", "#fff4e6", "#43386f", "#ffbd8a"].map { PlayColor.hex($0) }
    static let light: [UIColor] = ["#ff8a96", "#ffc27a", "#fff09a", "#8cf09a", "#b8f1ff", "#8fb0ff", "#cfa6ff", "#ffd0ea",
                                   "#cf9660", "#ffffff", "#8d80cc", "#ffe6cc"].map { PlayColor.hex($0) }
    static let combo: [UIColor] = ["#ffffff", "#fff3a0", "#ffd23a", "#ff9ad0", "#8ff5ff"].map { PlayColor.hex($0) }

    static let tongue = hex("#f2407a")
    static let tongueEdge = hex("#8f0f3e")
    static let tongueStripe = UIColor(red: 1, green: 190 / 255, blue: 212 / 255, alpha: 0.95)
    static let numberEdge = hex("#2a1840")
    static let sackEdge = hex("#5a2f12")
    static let popEdge = hex("#4a1259")
    static let gold = hex("#ffe27a")
    static let yellowRing = hex("#fff27a")
    static let redRing = hex("#ff4a5e")

    static func hex(_ text: String, alpha: CGFloat = 1) -> UIColor {
        let value = UInt64(text.dropFirst(), radix: 16) ?? 0
        return UIColor(red: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255,
                       blue: CGFloat(value & 255) / 255, alpha: alpha)
    }

    static func base(_ index: Int) -> UIColor { return base[max(0, min(11, index))] }
    static func light(_ index: Int) -> UIColor { return light[max(0, min(11, index))] }
}

/// Every texture of the play field. Candies sit in one atlas (one draw call for the whole picture).
/// Small effect pictures (ice, rings, shards, badges) are drawn once here with Core Graphics, the way play.js draws them.
@MainActor
final class PlayArt {
    static let shared = PlayArt()

    enum Face: Int, CaseIterable { case idle, open, happy, worry, blink }

    private let candyAtlas: SKTextureAtlas
    private var candies: [Int: SKTexture] = [:]
    private var frogs: [[SKTexture]] = []
    private var named: [String: SKTexture] = [:]

    let iceWhole: SKTexture
    let iceCracked: SKTexture
    let ring: SKTexture
    let shard: SKTexture
    let star: SKTexture
    let drop: SKTexture
    let dot: SKTexture
    let burp: SKTexture
    let shadow: SKTexture
    let tip: SKTexture
    let tongue: SKTexture
    let heart: SKTexture
    let arrow: SKTexture
    let pill: SKTexture
    let glow: SKTexture
    let badgeBlue: SKTexture
    let badgePink: SKTexture
    let badgeYellow: SKTexture

    private init() {
        var images: [String: UIImage] = [:]
        for name in PlayArt.candyNames + ["fx_spark"] {
            if let image = UIImage(named: name) { images[name] = image }
        }
        candyAtlas = SKTextureAtlas(dictionary: images)

        iceWhole = PlayArt.make(96) { PlayArt.drawIce($0, size: 96, cracked: false) }
        iceCracked = PlayArt.make(96) { PlayArt.drawIce($0, size: 96, cracked: true) }
        ring = PlayArt.make(CGSize(width: 120, height: 52)) { g in
            g.setStrokeColor(UIColor.white.cgColor)
            g.setLineWidth(3)
            g.strokeEllipse(in: CGRect(x: 2, y: 2, width: 116, height: 48))
        }
        shard = PlayArt.make(32) { g in
            g.setFillColor(UIColor.white.cgColor)
            g.addPath(UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 32, height: 32), cornerRadius: 9.6).cgPath)
            g.fillPath()
        }
        star = PlayArt.make(48) { g in
            g.setFillColor(UIColor.white.cgColor)
            for i in 0..<10 {
                let a = CGFloat(i) * .pi / 5
                let r: CGFloat = i % 2 == 1 ? 10.8 : 24
                let p = CGPoint(x: 24 + sin(a) * r, y: 24 - cos(a) * r)
                if i == 0 { g.move(to: p) } else { g.addLine(to: p) }
            }
            g.closePath()
            g.fillPath()
        }
        drop = PlayArt.make(CGSize(width: 20, height: 28)) { g in
            g.setFillColor(UIColor.white.cgColor)
            g.fillEllipse(in: CGRect(x: 0, y: 0, width: 20, height: 28))
        }
        dot = PlayArt.make(64) { g in
            g.setFillColor(UIColor.white.cgColor)
            g.fillEllipse(in: CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        burp = PlayArt.make(64) { g in
            g.setFillColor(UIColor(white: 1, alpha: 0.55).cgColor)
            g.setStrokeColor(UIColor.white.cgColor)
            g.setLineWidth(3)
            let rect = CGRect(x: 3, y: 3, width: 58, height: 58)
            g.fillEllipse(in: rect)
            g.strokeEllipse(in: rect)
        }
        shadow = PlayArt.make(CGSize(width: 72, height: 18)) { g in
            g.setFillColor(UIColor(red: 3 / 255, green: 22 / 255, blue: 40 / 255, alpha: 0.28).cgColor)
            g.fillEllipse(in: CGRect(x: 0, y: 0, width: 72, height: 18))
        }
        // A straight tongue, mouth at the bottom. A quarter of the width on each side is the dark edge.
        tongue = PlayArt.make(CGSize(width: 48, height: 16)) { g in
            g.setFillColor(PlayColor.tongueEdge.cgColor)
            g.fill(CGRect(x: 1, y: 0, width: 46, height: 16))
            g.setFillColor(PlayColor.tongue.cgColor)
            g.fill(CGRect(x: 12, y: 0, width: 24, height: 16))
            g.setFillColor(PlayColor.tongueStripe.cgColor)
            g.fill(CGRect(x: 27.5, y: 0, width: 8, height: 16))
        }
        tip = PlayArt.make(64) { g in
            let colors = [PlayColor.hex("#ffc2d6").cgColor, PlayColor.hex("#ff6f9e").cgColor, PlayColor.hex("#e02463").cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                         locations: [0, 0.35, 1]) {
                g.saveGState()
                g.addEllipse(in: CGRect(x: 3, y: 3, width: 58, height: 58))
                g.clip()
                g.drawRadialGradient(gradient, startCenter: CGPoint(x: 24, y: 22), startRadius: 1,
                                     endCenter: CGPoint(x: 32, y: 32), endRadius: 34, options: [.drawsAfterEndLocation])
                g.restoreGState()
            }
            g.setStrokeColor(PlayColor.tongueEdge.cgColor)
            g.setLineWidth(4)
            g.strokeEllipse(in: CGRect(x: 3, y: 3, width: 58, height: 58))
        }
        heart = PlayArt.make(48) { g in
            let r: CGFloat = 14
            g.translateBy(x: 24, y: 26)
            g.move(to: CGPoint(x: 0, y: r * 0.9))
            g.addCurve(to: CGPoint(x: 0, y: -r * 0.45), control1: CGPoint(x: -r * 1.6, y: -r * 0.2),
                       control2: CGPoint(x: -r * 0.8, y: -r * 1.3))
            g.addCurve(to: CGPoint(x: 0, y: r * 0.9), control1: CGPoint(x: r * 0.8, y: -r * 1.3),
                       control2: CGPoint(x: r * 1.6, y: -r * 0.2))
            g.closePath()
            let path = g.path
            g.setLineJoin(.round)
            g.setStrokeColor(UIColor.white.cgColor)
            g.setLineWidth(5)
            g.strokePath()
            if let path = path { g.addPath(path) }
            g.setFillColor(PlayColor.hex("#ff3b6e").cgColor)
            g.fillPath()
            g.setFillColor(UIColor(white: 1, alpha: 0.7).cgColor)
            g.fillEllipse(in: CGRect(x: -r * 0.62, y: -r * 0.57, width: r * 0.44, height: r * 0.44))
        }
        arrow = PlayArt.make(CGSize(width: 40, height: 44)) { g in
            g.translateBy(x: 20, y: 23)
            let points: [CGPoint] = [CGPoint(x: 0, y: 14), CGPoint(x: -15, y: -4), CGPoint(x: -6, y: -4), CGPoint(x: -6, y: -20),
                                     CGPoint(x: 6, y: -20), CGPoint(x: 6, y: -4), CGPoint(x: 15, y: -4)]
            g.addLines(between: points)
            g.closePath()
            let path = g.path
            g.setLineJoin(.round)
            g.setStrokeColor(PlayColor.hex("#4a2600").cgColor)
            g.setLineWidth(6)
            g.strokePath()
            if let path = path { g.addPath(path) }
            g.setFillColor(PlayColor.hex("#ffd24a").cgColor)
            g.fillPath()
        }
        pill = PlayArt.make(CGSize(width: 64, height: 36)) { g in
            g.setFillColor(UIColor(red: 10 / 255, green: 24 / 255, blue: 56 / 255, alpha: 0.82).cgColor)
            g.addPath(UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 64, height: 36), cornerRadius: 18).cgPath)
            g.fillPath()
        }
        glow = PlayArt.make(CGSize(width: 8, height: 40)) { g in
            let colors = [UIColor(red: 190 / 255, green: 250 / 255, blue: 1, alpha: 1).cgColor,
                          UIColor(red: 190 / 255, green: 250 / 255, blue: 1, alpha: 0).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
                g.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 40), options: [])
            }
        }
        badgeBlue = PlayArt.badge(top: "#8f9bff", bottom: "#4a55c8")
        badgePink = PlayArt.badge(top: "#ff8ab8", bottom: "#d82a72")
        badgeYellow = PlayArt.badge(top: "#fff27a", bottom: "#ffae12")
        frogs = CandyColor.allCases.map { color in
            Face.allCases.map { face in PlayArt.frogTexture(color.assetName, face) }
        }
    }

    static let candyNames: [String] = CandyColor.allCases.map { "candy_" + $0.assetName } + ["candy_gold", "candy_key"]

    /// "Bold candy shapes" (Settings): every colour gets a large white shape with a dark edge (setBold() in app.js).
    var isBold = false {
        didSet {
            guard isBold != oldValue else { return }
            candies = [:]
        }
    }
    private var boldAtlas: SKTextureAtlas?

    func candy(_ candy: Candy) -> SKTexture {
        let key = candy.code >= 32 ? candy.code : candy.colorIndex
        if let texture = candies[key] { return texture }
        if isBold && candy.code < 32 {
            let atlas = boldAtlas ?? PlayArt.makeBoldAtlas()
            boldAtlas = atlas
            let name = "bold_" + (CandyColor(rawValue: candy.colorIndex)?.assetName ?? "white")
            if atlas.textureNames.contains(name) {
                let texture = atlas.textureNamed(name)
                candies[key] = texture
                return texture
            }
        }
        let name: String
        if candy == .gold { name = "candy_gold" } else if candy == .key { name = "candy_key" } else {
            name = "candy_" + (CandyColor(rawValue: candy.colorIndex)?.assetName ?? "white")
        }
        let texture = candyAtlas.textureNames.contains(name) ? candyAtlas.textureNamed(name) : SKTexture(imageNamed: name)
        candies[key] = texture
        return texture
    }

    private static func makeBoldAtlas() -> SKTextureAtlas {
        var images: [String: UIImage] = [:]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        for color in CandyColor.allCases {
            guard let base = UIImage(named: "candy_" + color.assetName) else { continue }
            let isWhite = color == .white
            images["bold_" + color.assetName] = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format)
                .image { context in
                    let g = context.cgContext
                    base.draw(in: CGRect(x: 0, y: 0, width: 128, height: 128))
                    g.setFillColor(PlayColor.base(color.rawValue).withAlphaComponent(0.9).cgColor)
                    g.fillEllipse(in: CGRect(x: 20, y: 20, width: 88, height: 88))
                    g.translateBy(x: 64, y: 64)
                    let shape = boldShape(color)
                    g.setLineJoin(.round)
                    g.setLineWidth(12)
                    g.setStrokeColor(PlayColor.hex(isWhite ? "#5a3a78" : "#22123a").cgColor)
                    g.addPath(shape)
                    g.strokePath()
                    g.setFillColor(isWhite ? PlayColor.hex("#b58ad8").cgColor : UIColor.white.cgColor)
                    g.addPath(shape)
                    g.fillPath(using: .evenOdd)
                }
        }
        return SKTextureAtlas(dictionary: images)
    }

    /// `shape()` of app.js: one stamp per colour, about 60 pt wide around (0, 0), y down.
    private static func boldShape(_ color: CandyColor) -> CGPath {
        let p = CGMutablePath()
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            p.move(to: CGPoint(x: x + r, y: y))
            p.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
        }
        switch color {
        case .red:
            p.move(to: CGPoint(x: 0, y: 26))
            p.addCurve(to: CGPoint(x: 0, y: -14), control1: CGPoint(x: -44, y: -4), control2: CGPoint(x: -22, y: -36))
            p.addCurve(to: CGPoint(x: 0, y: 26), control1: CGPoint(x: 22, y: -36), control2: CGPoint(x: 44, y: -4))
        case .orange:
            circle(0, 0, 25)
            circle(0, 0, 11)
        case .yellow:
            for i in 0..<10 {
                let a = CGFloat(i) * .pi / 5, r: CGFloat = i % 2 == 1 ? 14 : 31
                let point = CGPoint(x: sin(a) * r, y: -cos(a) * r)
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
        case .green:
            for (x, y) in [(-12, -12), (12, -12), (-12, 12), (12, 12)] as [(CGFloat, CGFloat)] { circle(x, y, 13) }
        case .sky:
            p.move(to: CGPoint(x: 0, y: -31))
            p.addCurve(to: CGPoint(x: 22, y: 9), control1: CGPoint(x: 8, y: -14), control2: CGPoint(x: 22, y: -4))
            p.addArc(center: CGPoint(x: 0, y: 9), radius: 22, startAngle: 0, endAngle: .pi, clockwise: false)
            p.addCurve(to: CGPoint(x: 0, y: -31), control1: CGPoint(x: -22, y: -4), control2: CGPoint(x: -8, y: -14))
        case .blue:
            p.addLines(between: [CGPoint(x: 0, y: -31), CGPoint(x: 23, y: 0), CGPoint(x: 0, y: 31), CGPoint(x: -23, y: 0)])
        case .purple:
            p.addArc(center: CGPoint(x: 3, y: 0), radius: 27, startAngle: 0.9, endAngle: 5.38, clockwise: false)
            p.addQuadCurve(to: CGPoint(x: 20, y: 21), control: CGPoint(x: -14, y: 0))
        case .pink:
            for i in 0..<5 {
                let a = CGFloat(i) * 1.2566 - 1.57
                circle(cos(a) * 16, sin(a) * 16, 12)
            }
        case .brown:
            p.addLines(between: [CGPoint(x: 0, y: -27), CGPoint(x: 28, y: 21), CGPoint(x: -28, y: 21)])
        case .white:
            circle(0, 0, 17)
        case .black:
            for s in [CGFloat(-1), CGFloat(1)] {
                p.addLines(between: [CGPoint(x: -24 * s - 6, y: -18), CGPoint(x: -24 * s + 6 * s, y: -26),
                                     CGPoint(x: 26 * s, y: 18), CGPoint(x: 18 * s, y: 26), CGPoint(x: -26 * s, y: -18)])
            }
        case .peach:
            for i in 0..<6 {
                let a = CGFloat(i) * .pi / 3 + 0.52
                let point = CGPoint(x: cos(a) * 26, y: sin(a) * 26)
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
        }
        p.closeSubpath()
        return p
    }

    var spark: SKTexture {
        if let texture = named["fx_spark"] { return texture }
        let texture = candyAtlas.textureNames.contains("fx_spark") ? candyAtlas.textureNamed("fx_spark")
            : SKTexture(imageNamed: "fx_spark")
        named["fx_spark"] = texture
        return texture
    }

    func frog(_ color: Int, _ face: Face) -> SKTexture {
        return frogs[max(0, min(11, color))][face.rawValue]
    }

    /// Sprites from the asset catalog: pad, pad_gold, sack, snail, lock.
    func sprite(_ name: String) -> SKTexture {
        if let texture = named[name] { return texture }
        let texture = SKTexture(imageNamed: name)
        named[name] = texture
        return texture
    }

    // MARK: Ready before they are seen

    /// Sends the pictures of a level to the graphics chip ahead of time. Without this each frog, face and hat was read
    /// and unpacked in the very frame in which it first showed up.
    func preload(colors: Set<Int>, sprites: [String]) {
        var textures = colors.flatMap { color in Face.allCases.map { frog(color, $0) } }
        textures += sprites.map { sprite($0) }
        textures += [iceWhole, iceCracked, ring, shard, star, drop, dot, burp, shadow, tip, tongue, heart, badgeYellow, spark]
        textures += colors.map { candy(Candy(code: $0)) }
        SKTexture.preload(textures) {}
    }

    // MARK: Drawing helpers

    static func make(_ side: CGFloat, _ draw: (CGContext) -> Void) -> SKTexture {
        return make(CGSize(width: side, height: side), draw)
    }

    static func make(_ size: CGSize, _ draw: (CGContext) -> Void) -> SKTexture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in draw(context.cgContext) }
        return SKTexture(image: image)
    }

    private static func badge(top: String, bottom: String) -> SKTexture {
        return make(44) { g in
            g.setFillColor(UIColor(red: 0, green: 10 / 255, blue: 30 / 255, alpha: 0.35).cgColor)
            g.fillEllipse(in: CGRect(x: 1, y: 4, width: 42, height: 40))
            g.setFillColor(UIColor.white.cgColor)
            g.fillEllipse(in: CGRect(x: 1, y: 1, width: 42, height: 42))
            let colors = [hexColor(top), hexColor(bottom)]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
                g.saveGState()
                g.addEllipse(in: CGRect(x: 4, y: 4, width: 36, height: 36))
                g.clip()
                g.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 4), end: CGPoint(x: 0, y: 40), options: [])
                g.restoreGState()
            }
        }
    }

    private static func hexColor(_ text: String) -> CGColor { return PlayColor.hex(text).cgColor }

    /// The blink face is the open body with the closed eyes (top 40 %) of the happy face, as in play.js.
    private static func frogTexture(_ name: String, _ face: Face) -> SKTexture {
        switch face {
        case .idle: return SKTexture(imageNamed: "frog_\(name)_idle")
        case .open: return SKTexture(imageNamed: "frog_\(name)_open")
        case .happy: return SKTexture(imageNamed: "frog_\(name)_happy")
        case .worry: return SKTexture(imageNamed: "frog_\(name)_worry")
        case .blink:
            guard let idle = UIImage(named: "frog_\(name)_idle"), let happy = UIImage(named: "frog_\(name)_happy") else {
                return SKTexture(imageNamed: "frog_\(name)_happy")
            }
            let size = idle.size
            let format = UIGraphicsImageRendererFormat()
            format.scale = idle.scale
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                let g = context.cgContext
                let cut = size.height * 0.40
                g.saveGState()
                g.clip(to: CGRect(x: 0, y: cut, width: size.width, height: size.height - cut))
                idle.draw(in: CGRect(origin: .zero, size: size))
                g.restoreGState()
                g.saveGState()
                g.clip(to: CGRect(x: 0, y: 0, width: size.width, height: cut))
                happy.draw(in: CGRect(origin: .zero, size: size))
                g.restoreGState()
            }
            return SKTexture(image: image)
        }
    }

    /// `ice` in play.js: a frosty glass square, a snow flake when whole, white cracks when cracked.
    private static func drawIce(_ b: CGContext, size z: CGFloat, cracked: Bool) {
        let rect = CGRect(x: 3, y: 3, width: z - 6, height: z - 6)
        let colors: [CGColor] = cracked
            ? [UIColor(red: 235 / 255, green: 252 / 255, blue: 1, alpha: 0.42).cgColor,
               UIColor(red: 160 / 255, green: 225 / 255, blue: 1, alpha: 0.20).cgColor,
               UIColor(red: 220 / 255, green: 248 / 255, blue: 1, alpha: 0.36).cgColor]
            : [UIColor(red: 240 / 255, green: 253 / 255, blue: 1, alpha: 0.86).cgColor,
               UIColor(red: 170 / 255, green: 228 / 255, blue: 1, alpha: 0.62).cgColor,
               UIColor(red: 214 / 255, green: 246 / 255, blue: 1, alpha: 0.80).cgColor]
        b.saveGState()
        b.addPath(UIBezierPath(roundedRect: rect, cornerRadius: 22).cgPath)
        b.clip()
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.5, 1]) {
            b.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: z, y: z), options: [])
        }
        b.restoreGState()
        b.setStrokeColor(UIColor(white: 1, alpha: cracked ? 0.75 : 1).cgColor)
        b.setLineWidth(6)
        b.addPath(UIBezierPath(roundedRect: CGRect(x: 5, y: 5, width: z - 10, height: z - 10), cornerRadius: 20).cgPath)
        b.strokePath()
        b.setLineCap(.round)
        b.setLineWidth(7)
        b.setStrokeColor(UIColor(white: 1, alpha: 0.95).cgColor)
        b.move(to: CGPoint(x: 22, y: 42)); b.addLine(to: CGPoint(x: 42, y: 22))
        b.move(to: CGPoint(x: 24, y: 58)); b.addLine(to: CGPoint(x: 32, y: 50))
        b.strokePath()
        if cracked {
            let crack: [[CGPoint]] = [
                [CGPoint(x: 50, y: 6), CGPoint(x: 42, y: 34), CGPoint(x: 58, y: 48), CGPoint(x: 40, y: 66), CGPoint(x: 48, y: 90)],
                [CGPoint(x: 58, y: 48), CGPoint(x: 88, y: 40)],
                [CGPoint(x: 42, y: 34), CGPoint(x: 12, y: 46)]
            ]
            for (width, color) in [(CGFloat(4), UIColor.white), (CGFloat(1.5), UIColor(red: 60 / 255, green: 130 / 255, blue: 180 / 255, alpha: 0.8))] {
                b.setLineWidth(width)
                b.setStrokeColor(color.cgColor)
                for line in crack { b.addLines(between: line) }
                b.strokePath()
            }
        } else {
            b.setStrokeColor(UIColor(red: 70 / 255, green: 150 / 255, blue: 205 / 255, alpha: 0.75).cgColor)
            b.setLineWidth(5)
            for i in 0..<3 {
                b.saveGState()
                b.translateBy(x: 54, y: 56)
                b.rotate(by: CGFloat(i) * .pi / 3)
                b.move(to: CGPoint(x: 0, y: -20)); b.addLine(to: CGPoint(x: 0, y: 20))
                b.move(to: CGPoint(x: -6, y: -15)); b.addLine(to: CGPoint(x: 0, y: -9)); b.addLine(to: CGPoint(x: 6, y: -15))
                b.move(to: CGPoint(x: -6, y: 15)); b.addLine(to: CGPoint(x: 0, y: 9)); b.addLine(to: CGPoint(x: 6, y: 15))
                b.strokePath()
                b.restoreGState()
            }
        }
    }

    // MARK: Static field picture

    /// Bamboo frame with a dark glass back, the empty cells and the lanes, drawn once per layout (frame() and lane() in play.js).
    /// All coordinates are from the top left of the scene.
    static func fieldImage(_ l: PlayLayout, columns: Int, rows: Int) -> SKTexture {
        // Asked for up to four times while a level opens, nearly always with the same numbers. It takes many frames to draw.
        let key = [l.width, l.height, l.cell, l.pictureLeft, l.topY, l.baseY, l.laneTop, l.laneWidth, CGFloat(columns), CGFloat(rows)] + l.laneX
        if key == fieldKey, let field = fieldTexture { return field }
        let field = drawField(l, columns: columns, rows: rows)
        fieldKey = key
        fieldTexture = field
        return field
    }

    private static var fieldKey: [CGFloat] = []
    private static var fieldTexture: SKTexture?

    private static func drawField(_ l: PlayLayout, columns: Int, rows: Int) -> SKTexture {
        return make(CGSize(width: max(1, l.width), height: max(1, l.height))) { b in
            let x0 = l.pictureLeft - 6, x1 = l.width - x0, y0 = l.topY - 7, y1 = l.baseY + 5, bw: CGFloat = 11
            let back = UIBezierPath(roundedRect: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), cornerRadius: 10).cgPath
            b.saveGState()
            b.setShadow(offset: CGSize(width: 0, height: 8), blur: 22,
                        color: UIColor(red: 4 / 255, green: 16 / 255, blue: 40 / 255, alpha: 0.45).cgColor)
            b.setFillColor(UIColor(red: 14 / 255, green: 30 / 255, blue: 70 / 255, alpha: 0.62).cgColor)
            b.addPath(back)
            b.fillPath()
            b.restoreGState()
            b.saveGState()
            b.addPath(back)
            b.clip()
            let sheen = [UIColor(white: 1, alpha: 0.10).cgColor, UIColor(white: 1, alpha: 0).cgColor,
                         UIColor(red: 120 / 255, green: 220 / 255, blue: 1, alpha: 0.16).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sheen as CFArray, locations: [0, 0.5, 1]) {
                b.drawLinearGradient(gradient, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [])
            }
            b.restoreGState()
            b.setFillColor(UIColor(white: 1, alpha: 0.045).cgColor)
            let c = l.cell
            for i in 0..<columns {
                for j in 0..<rows {
                    let rect = CGRect(x: l.pictureLeft + CGFloat(i) * c + 1, y: l.baseY - CGFloat(j + 1) * c + 1,
                                      width: c - 2, height: c - 2)
                    b.addPath(UIBezierPath(roundedRect: rect, cornerRadius: c * 0.24).cgPath)
                }
            }
            b.fillPath()

            func bamboo(_ x: CGFloat, _ y: CGFloat, _ length: CGFloat, vertical: Bool) {
                b.saveGState()
                b.translateBy(x: x, y: y)
                if vertical { b.rotate(by: .pi / 2) }
                let body = UIBezierPath(roundedRect: CGRect(x: 0, y: -bw / 2, width: length, height: bw), cornerRadius: 5).cgPath
                b.saveGState()
                b.setShadow(offset: CGSize(width: 0, height: vertical ? 0 : 3), blur: 6,
                            color: UIColor(red: 0, green: 10 / 255, blue: 30 / 255, alpha: 0.35).cgColor)
                b.setFillColor(PlayColor.hex("#d9962e").cgColor)
                b.addPath(body)
                b.fillPath()
                b.restoreGState()
                b.saveGState()
                b.addPath(body)
                b.clip()
                let stops = [PlayColor.hex(vertical ? "#7a4a12" : "#fff0b0").cgColor, PlayColor.hex("#f3c65a").cgColor,
                             PlayColor.hex("#d9962e").cgColor, PlayColor.hex(vertical ? "#ffe9a0" : "#7a4a12").cgColor]
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops as CFArray,
                                             locations: [0, 0.3, 0.62, 1]) {
                    b.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -bw / 2), end: CGPoint(x: 0, y: bw / 2), options: [])
                }
                b.restoreGState()
                var s: CGFloat = 46 * 0.6
                while s < length - 12 {
                    b.setFillColor(UIColor(red: 110 / 255, green: 62 / 255, blue: 10 / 255, alpha: 0.55).cgColor)
                    b.fill(CGRect(x: s, y: -bw / 2, width: 2, height: bw))
                    b.setFillColor(PlayColor.hex("#ffe39a").cgColor)
                    b.addPath(UIBezierPath(roundedRect: CGRect(x: s - 3.5, y: -bw / 2 - 1.2, width: 3.5, height: bw + 2.4),
                                           cornerRadius: 1.6).cgPath)
                    b.fillPath()
                    s += 46
                }
                b.restoreGState()
            }
            bamboo(x0 - 4, y0 - 6, y1 - y0 + 10, vertical: true)
            bamboo(x1 + 4, y0 - 6, y1 - y0 + 10, vertical: true)
            bamboo(x0 - 20, y0 - 4, x1 - x0 + 40, vertical: false)
            for (index, corner) in [CGPoint(x: x0 - 4, y: y0 - 4), CGPoint(x: x1 + 4, y: y0 - 4)].enumerated() {
                b.saveGState()
                b.translateBy(x: corner.x, y: corner.y)
                b.setLineCap(.round)
                b.setStrokeColor(PlayColor.hex("#2f9e3c").cgColor)
                b.setLineWidth(4)
                for r in -1...1 {
                    b.move(to: CGPoint(x: -8, y: CGFloat(r) * 4 - 5)); b.addLine(to: CGPoint(x: 8, y: CGFloat(r) * 4 + 5))
                }
                b.strokePath()
                b.setStrokeColor(PlayColor.hex("#7fe06a").cgColor)
                b.setLineWidth(1.4)
                for r in -1...1 {
                    b.move(to: CGPoint(x: -8, y: CGFloat(r) * 4 - 6)); b.addLine(to: CGPoint(x: 8, y: CGFloat(r) * 4 + 4))
                }
                b.strokePath()
                let leaves: [(CGFloat, CGFloat, CGFloat)] = [(-1, -14, -0.7), (1, -11, 0.6),
                                                             (index == 1 ? 1 : -1, 12, index == 1 ? 2.2 : -2.2)]
                for leaf in leaves {
                    b.saveGState()
                    b.rotate(by: leaf.2)
                    let path = CGMutablePath()
                    path.move(to: CGPoint(x: 0, y: -2))
                    path.addQuadCurve(to: CGPoint(x: 0, y: -25), control: CGPoint(x: -9, y: -12))
                    path.addQuadCurve(to: CGPoint(x: 0, y: -2), control: CGPoint(x: 9, y: -12))
                    b.addPath(path)
                    b.saveGState()
                    b.clip()
                    let leafColors = [PlayColor.hex("#8fe85a").cgColor, PlayColor.hex("#1f8f3e").cgColor]
                    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: leafColors as CFArray,
                                                 locations: [0, 1]) {
                        b.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -22), end: .zero, options: [])
                    }
                    b.restoreGState()
                    b.setStrokeColor(UIColor(white: 1, alpha: 0.45).cgColor)
                    b.setLineWidth(1)
                    b.move(to: CGPoint(x: 0, y: -5)); b.addLine(to: CGPoint(x: 0, y: -20))
                    b.strokePath()
                    b.restoreGState()
                }
                b.restoreGState()
            }

            // Lanes.
            for lane in 0..<l.laneX.count {
                let rect = l.laneRect(lane)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 18).cgPath
                b.saveGState()
                b.addPath(path)
                b.clip()
                let laneColors = [UIColor(red: 8 / 255, green: 36 / 255, blue: 66 / 255, alpha: 0.46).cgColor,
                                  UIColor(red: 8 / 255, green: 36 / 255, blue: 66 / 255, alpha: 0.16).cgColor]
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: laneColors as CFArray,
                                             locations: [0, 1]) {
                    b.drawLinearGradient(gradient, start: CGPoint(x: 0, y: rect.minY), end: CGPoint(x: 0, y: rect.maxY), options: [])
                }
                b.restoreGState()
                b.setStrokeColor(UIColor(red: 200 / 255, green: 245 / 255, blue: 1, alpha: 0.30).cgColor)
                b.setLineWidth(1.5)
                b.addPath(UIBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 17).cgPath)
                b.strokePath()
            }
        }
    }

    /// The chain over a locked lane: dark glass and a dashed yellow cross (lock() in play.js). The lock sprite sits on top.
    static func chainImage(width w: CGFloat, height h: CGFloat) -> SKTexture {
        return make(CGSize(width: max(1, w), height: max(1, h))) { g in
            g.setFillColor(UIColor(red: 12 / 255, green: 22 / 255, blue: 58 / 255, alpha: 0.55).cgColor)
            g.addPath(UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerRadius: 18).cgPath)
            g.fillPath()
            g.setStrokeColor(PlayColor.hex("#ffcf3a").cgColor)
            g.setLineWidth(5)
            g.setLineDash(phase: 0, lengths: [9, 5])
            g.move(to: CGPoint(x: 6, y: 18)); g.addLine(to: CGPoint(x: w - 6, y: h - 18))
            g.move(to: CGPoint(x: w - 6, y: 18)); g.addLine(to: CGPoint(x: 6, y: h - 18))
            g.strokePath()
        }
    }
}
