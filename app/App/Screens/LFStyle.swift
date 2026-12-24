import SwiftUI
import UIKit

// MARK: - Colours and fonts (tokens.json)

extension Color {
    init(lfHex hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

enum LF {
    static let ink = Color(lfHex: 0x2D1F45)
    static let inkSoft = Color(lfHex: 0x6D5C86)
    static let card = Color(lfHex: 0xFFFAF0)
    static let cardBottom = Color(lfHex: 0xFDF1D8)
    static let cardEdge = Color(lfHex: 0xC9AB6A)
    static let cardLine = Color(lfHex: 0xF0DFB4)
    static let hud = Color(lfHex: 0x0A1C3E, alpha: 0.72)
    static let scrim = Color(lfHex: 0x081234, alpha: 0.66)
    static let outline = Color(lfHex: 0x14406A)
    static let gold = Color(lfHex: 0xFFC52E)
    static let red = Color(lfHex: 0xD42452)
    static let green = Color(lfHex: 0x2FAE45)
    static let pondBlue = Color(lfHex: 0x12586A)

    /// Baloo 2 from Resources/fonts through the kit's FontRegistry. Scales with Dynamic Type when `relativeTo` is set.
    static func font(_ size: CGFloat, _ weight: Int = 800, relativeTo style: Font.TextStyle? = nil) -> Font {
        let file: String
        switch weight {
        case ..<650: file = "baloo-2-600"
        case 650..<750: file = "baloo-2-700"
        default: file = "baloo-2-800"
        }
        if let name = FontRegistry.postScriptName(file: file) {
            if let style = style {
                return Font.custom(name, size: size, relativeTo: style)
            }
            return Font.custom(name, fixedSize: size)
        }
        return Font.system(size: size, weight: weight >= 750 ? .heavy : .semibold, design: .rounded)
    }

    /// Body text in cards and lists: grows with Dynamic Type.
    static func body(_ size: CGFloat = 18, _ weight: Int = 600) -> Font {
        return font(size, weight, relativeTo: .body)
    }

    static let candyHex: [Character: UInt32] = [
        "r": 0xF0203C, "o": 0xFF7A12, "y": 0xFFC81A, "g": 0x20B84A, "s": 0x2CC3F4, "b": 0x2454EE,
        "p": 0x8B3DF0, "k": 0xFF78BB, "n": 0x8A4A24, "w": 0xFFF4E6, "c": 0x43386F, "a": 0xFFBD8A,
        "*": 0xFFC52E, "!": 0x2CC3F4,
    ]

    static let candyName: [Character: String] = [
        "r": "red", "o": "orange", "y": "yellow", "g": "green", "s": "sky", "b": "blue",
        "p": "purple", "k": "pink", "n": "brown", "w": "white", "c": "black", "a": "peach",
    ]

    static var isShortPhone: Bool {
        return UIScreen.main.bounds.height < 720
    }
}

// MARK: - Buttons (tokens.colors.button)

enum LFTone {
    case green, pink, yellow, blue, purple, grey

    var top: Color {
        switch self {
        case .green: return Color(lfHex: 0x5FD64C)
        case .pink: return Color(lfHex: 0xFF7FA8)
        case .yellow: return Color(lfHex: 0xFFDF5A)
        case .blue: return Color(lfHex: 0x62C4FF)
        case .purple: return Color(lfHex: 0xB98CFF)
        case .grey: return Color(lfHex: 0xB9BFD2)
        }
    }

    var bottom: Color {
        switch self {
        case .green: return Color(lfHex: 0x22963A)
        case .pink: return Color(lfHex: 0xDF2566)
        case .yellow: return Color(lfHex: 0xF79B0C)
        case .blue: return Color(lfHex: 0x1C74DD)
        case .purple: return Color(lfHex: 0x6B35D8)
        case .grey: return Color(lfHex: 0x7D86A3)
        }
    }

    var lip: Color {
        switch self {
        case .green: return Color(lfHex: 0x0F6426)
        case .pink: return Color(lfHex: 0x96103F)
        case .yellow: return Color(lfHex: 0xA85A00)
        case .blue: return Color(lfHex: 0x0C4391)
        case .purple: return Color(lfHex: 0x40189A)
        case .grey: return Color(lfHex: 0x4F5876)
        }
    }

    var stroke: Color {
        switch self {
        case .green: return Color(lfHex: 0x0C5420)
        case .pink: return Color(lfHex: 0x8A0F3A)
        case .yellow: return Color(lfHex: 0x8F4A00)
        case .blue: return Color(lfHex: 0x0B3C84)
        case .purple: return Color(lfHex: 0x3B158F)
        case .grey: return Color(lfHex: 0x49526E)
        }
    }
}

enum LFButtonSize {
    case big, normal, small

    var height: CGFloat {
        switch self {
        case .big: return LF.isShortPhone ? 62 : 74
        case .normal: return 56
        case .small: return 44
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .big: return LF.isShortPhone ? 27 : 32
        case .normal: return 23
        case .small: return 17
        }
    }

    var radius: CGFloat {
        switch self {
        case .big: return 28
        case .normal: return 22
        case .small: return 16
        }
    }

    var stroke: CGFloat {
        switch self {
        case .small: return 1.5
        default: return 2
        }
    }

    var lip: CGFloat {
        return self == .small ? 4 : 6
    }
}

/// The candy button of the prototype: gradient, glossy top, darker lip, sinks on press.
struct LFButtonStyle: ButtonStyle {
    var tone: LFTone = .green
    var size: LFButtonSize = .normal
    var wide = false

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: size.radius, style: .continuous)
        return configuration.label
            .font(LF.font(size.fontSize))
            .foregroundStyle(Color.white)
            .lfStroke(tone.stroke, width: size.stroke)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, size == .small ? 12 : 22)
            .padding(.top, 3)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: size.height)
            .background(
                shape
                    .fill(LinearGradient(colors: [tone.top, tone.bottom], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        RoundedRectangle(cornerRadius: size.radius * 0.75, style: .continuous)
                            .fill(LinearGradient(colors: [Color.white.opacity(0.62), Color.white.opacity(0.1)],
                                                 startPoint: .top, endPoint: .bottom))
                            .frame(height: size.height * 0.42)
                            .padding(.horizontal, 7)
                            .padding(.top, 4)
                    }
                    .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 2))
            )
            .offset(y: down ? size.lip - 1 : 0)
            .background(shape.fill(tone.lip).offset(y: size.lip))
            // One shadow for the whole button. Without this every dark copy of the outlined text casts its own.
            .compositingGroup()
            .shadow(color: Color(lfHex: 0x05142D, alpha: 0.3), radius: 8, y: 8)
            .padding(.bottom, size.lip)
            .scaleEffect(down ? 0.985 : 1)
            .animation(.easeOut(duration: 0.09), value: down)
            .contentShape(Rectangle())
    }
}

extension View {
    func lfButton(_ tone: LFTone = .green, _ size: LFButtonSize = .normal, wide: Bool = false) -> some View {
        return buttonStyle(LFButtonStyle(tone: tone, size: size, wide: wide))
    }
}

/// Plain press feedback for tiles, pads and cells.
struct LFPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(y: configuration.isPressed ? 3 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

// MARK: - Outlined text

private struct LFOutlineCopyKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True inside the dark copies that make an outline. Pictures leave themselves out there (R02-10).
    fileprivate(set) var lfIsOutlineCopy: Bool {
        get { return self[LFOutlineCopyKey.self] }
        set { self[LFOutlineCopyKey.self] = newValue }
    }
}

private struct LFStrokeModifier: ViewModifier {
    let color: Color
    let width: CGFloat

    func body(content: Content) -> some View {
        // Shadows in a chain also shadow each other, so the edge grew thick and slid down (R01 B-057).
        // Here: dark copies of the white text in a ring, and the lower half once more 2 pt down as the lip.
        // White times a colour is that colour, so this needs white (or nearly white) text.
        let count = width > 2.5 ? 16 : 12
        content.background {
            ZStack {
                ForEach(0..<count, id: \.self) { index in
                    let angle = Double(index) / Double(count) * 2 * Double.pi
                    let x = CGFloat(cos(angle)) * width
                    let y = CGFloat(sin(angle)) * width
                    content.colorMultiply(color).offset(x: x, y: y)
                    if y >= 0 { content.colorMultiply(color).offset(x: x, y: y + min(2, width)) }
                }
            }
            .environment(\.lfIsOutlineCopy, true)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
    }
}

extension View {
    /// The thick dark edge round white title text (paint-order: stroke in the prototype).
    func lfStroke(_ color: Color, width: CGFloat = 2) -> some View {
        return modifier(LFStrokeModifier(color: color, width: width))
    }
}

/// White title with a blue edge, as in the sheet titles ("Gallery", "Shop").
struct LFTitle: View {
    let text: String
    var size: CGFloat = 28
    var edge: Color = LF.outline

    var body: some View {
        Text(text)
            .font(LF.font(size))
            .foregroundStyle(Color.white)
            .lfStroke(edge, width: 2.5)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Icons drawn as shapes (no SF Symbols as game art)

struct LFGlyph: View {
    enum Kind { case pause, gear, close, play, check, back }
    let kind: Kind
    var color: Color = .white
    var size: CGFloat = 26

    var body: some View {
        Canvas { context, canvas in
            let s = canvas.width / 26
            switch kind {
            case .pause:
                context.fill(Path(roundedRect: CGRect(x: 5 * s, y: 4 * s, width: 6 * s, height: 18 * s), cornerRadius: 2.6 * s), with: .color(color))
                context.fill(Path(roundedRect: CGRect(x: 15 * s, y: 4 * s, width: 6 * s, height: 18 * s), cornerRadius: 2.6 * s), with: .color(color))
            case .close:
                var path = Path()
                path.move(to: CGPoint(x: 6 * s, y: 6 * s)); path.addLine(to: CGPoint(x: 20 * s, y: 20 * s))
                path.move(to: CGPoint(x: 20 * s, y: 6 * s)); path.addLine(to: CGPoint(x: 6 * s, y: 20 * s))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 4.6 * s, lineCap: .round))
            case .back:
                var path = Path()
                path.move(to: CGPoint(x: 16 * s, y: 5 * s)); path.addLine(to: CGPoint(x: 8 * s, y: 13 * s)); path.addLine(to: CGPoint(x: 16 * s, y: 21 * s))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 4.6 * s, lineCap: .round, lineJoin: .round))
            case .play:
                var path = Path()
                path.move(to: CGPoint(x: 7 * s, y: 4 * s)); path.addLine(to: CGPoint(x: 21 * s, y: 13 * s)); path.addLine(to: CGPoint(x: 7 * s, y: 22 * s)); path.closeSubpath()
                context.fill(path, with: .color(color))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.5 * s, lineJoin: .round))
            case .check:
                context.fill(Path(ellipseIn: CGRect(x: 1 * s, y: 1 * s, width: 24 * s, height: 24 * s)), with: .color(Color(lfHex: 0x5FD64C)))
                var path = Path()
                path.move(to: CGPoint(x: 7.5 * s, y: 13.5 * s)); path.addLine(to: CGPoint(x: 11.5 * s, y: 17.5 * s)); path.addLine(to: CGPoint(x: 19 * s, y: 9 * s))
                context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 3.6 * s, lineCap: .round, lineJoin: .round))
            case .gear:
                let center = CGPoint(x: 13 * s, y: 13 * s)
                var path = Path()
                let teeth = 8
                for index in 0..<(teeth * 2) {
                    let angle = Double(index) * .pi / Double(teeth) - .pi / 2
                    let radius = (index % 2 == 0 ? 11.6 : 8.6) * s
                    let spread = 0.22
                    let first = CGPoint(x: center.x + CGFloat(cos(angle - spread)) * radius, y: center.y + CGFloat(sin(angle - spread)) * radius)
                    let second = CGPoint(x: center.x + CGFloat(cos(angle + spread)) * radius, y: center.y + CGFloat(sin(angle + spread)) * radius)
                    if index == 0 { path.move(to: first) } else { path.addLine(to: first) }
                    path.addLine(to: second)
                }
                path.closeSubpath()
                path.addEllipse(in: CGRect(x: center.x - 4.4 * s, y: center.y - 4.4 * s, width: 8.8 * s, height: 8.8 * s))
                context.fill(path, with: .color(color), style: FillStyle(eoFill: true))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Small parts

/// The blue rounded square button of the HUD (pause, settings).
struct LFRoundButton: View {
    let glyph: LFGlyph.Kind
    let label: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(LinearGradient(colors: [Color(lfHex: 0x4AA3C8), Color(lfHex: 0x1F5F8F)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 2))
                .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color(lfHex: 0x0E3A60)).offset(y: 4))
                .overlay(LFGlyph(kind: glyph).shadow(color: Color(lfHex: 0x06223E, alpha: 0.7), radius: 0, y: 2))
                .frame(width: 48, height: 48)
        }
        .buttonStyle(LFPressStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// The red close button that sits on the top right corner of cards.
struct LFCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(LinearGradient(colors: [Color(lfHex: 0xFF8C96), Color(lfHex: 0xD6284A)], startPoint: .top, endPoint: .bottom))
                .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Color(lfHex: 0x8A0F3A)).offset(y: 4))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Color.white, lineWidth: 3))
                .overlay(LFGlyph(kind: .close, size: 22))
                .frame(width: 46, height: 46)
        }
        .buttonStyle(LFPressStyle())
        .accessibilityLabel(L("common.close"))
        .accessibilityIdentifier("button.close")
    }
}

/// Dark rounded pill with the coin and the amount. Tapping it opens the shop when `action` is set.
struct LFCoinPill: View {
    let coins: Int
    var action: (() -> Void)?

    var body: some View {
        let content = HStack(spacing: 6) {
            Image("coin").resizable().scaledToFit().frame(width: 34, height: 34)
            Text(LFText.number(coins))
                .font(LF.font(20))
                .foregroundStyle(Color.white)
                .monospacedDigit()
                .lineLimit(1)
            if action != nil {
                Text("+")
                    .font(LF.font(20))
                    .foregroundStyle(Color.white)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 9).fill(LinearGradient(colors: [Color(lfHex: 0x7BE05A), Color(lfHex: 0x27963A)], startPoint: .top, endPoint: .bottom)))
                    .padding(.trailing, -6)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .frame(height: 44)
        .background(Capsule().fill(LF.hud).overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 2)))

        return Group {
            if let action = action {
                Button(action: action) { content }
                    .buttonStyle(LFPressStyle())
                    .accessibilityIdentifier("button.coins")
            } else {
                content
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("a11y.coins", ["n": coins]))
        .accessibilityAddTraits(action == nil ? [] : .isButton)
    }
}

/// Yellow progress bar of the HUD and the gift bar.
struct LFBar: View {
    let value: Double
    var height: CGFloat = 14
    var track: Color = Color.black.opacity(0.35)

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule()
                    .fill(LinearGradient(colors: [Color(lfHex: 0xFFE98A), Color(lfHex: 0xFFAE12)], startPoint: .top, endPoint: .bottom))
                    .frame(width: max(0, min(1, value)) * geometry.size.width)
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.35), value: value)
    }
}

/// Image of an asset with a hat on top, at the position of the prototype (64.5 % wide, 17.7 % in, 22.6 % above).
struct LFFrogWithHat: View {
    let frog: String
    let hat: String?
    var size: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The hat is BEHIND the head: its brim must not cover the eyes (R01 B-030).
            if let hat = hat, !hat.isEmpty {
                Image("hat_\(hat)")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.645, height: size * 0.645)
                    .offset(x: size * 0.177, y: -size * 0.226)
            }
            Image(frog).resizable().scaledToFit().frame(width: size, height: size)
        }
        .frame(width: size, height: size)
    }
}

/// The yellow "+35" box with a coin or another picture.
struct LFGain: View {
    let image: String
    let text: String
    var size: CGFloat = 30
    /// Shares a row evenly with its neighbors; the text shrinks before anything touches the card's edge (R01 B-034).
    var isWide = false

    var body: some View {
        HStack(spacing: isWide ? 4 : 7) {
            Image(image).resizable().scaledToFit().frame(height: size * (isWide ? 1.15 : 1.33))
            Text(text).font(LF.font(size)).foregroundStyle(Color(lfHex: 0x8A4A00)).monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(isWide ? 0.7 : 1)
        }
        .padding(.leading, isWide ? 6 : 8)
        .padding(.trailing, isWide ? 8 : 20)
        .frame(maxWidth: isWide ? .infinity : nil)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(lfHex: 0xFFF3C8)).overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color(lfHex: 0xF2D98A), lineWidth: 2)))
        .accessibilityElement(children: .combine)
    }
}

/// Label with a picture in front, for buttons: play triangle on rewarded buttons, coin on coin buttons.
struct LFLabel: View {
    enum Lead { case none, play, image(String) }
    @Environment(\.lfIsOutlineCopy) private var isOutlineCopy
    let text: String
    var lead: Lead = .none

    var body: some View {
        HStack(spacing: 8) {
            switch lead {
            case .none:
                EmptyView()
            case .play:
                LFGlyph(kind: .play, size: 20)
            case .image(let name):
                // Only the text gets the dark edge, the coin does not.
                Image(name).resizable().scaledToFit().frame(height: 26).opacity(isOutlineCopy ? 0 : 1)
            }
            Text(text)
        }
    }
}
