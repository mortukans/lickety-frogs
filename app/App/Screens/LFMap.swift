import SwiftUI

/// Screen 07: 300 pads on a winding path, top = level 300, bottom = level 1. Opens at the current level,
/// the background follows the world in view. Rows are lazy, so only what is on screen is built.
struct LFMapView: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var economy: Economy
    @EnvironmentObject private var save: SaveStore
    @Binding var world: Int

    @State private var topRow: Int?
    @State private var didScroll = false

    static let step: CGFloat = 92
    static let signHeight: CGFloat = 96

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let current = app.currentLevel
            ZStack(alignment: .top) {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            Color.clear.frame(height: 120)
                            ForEach(Array((1...app.levelCount).reversed()), id: \.self) { number in
                                LFMapRow(number: number, width: width, current: current,
                                         stars: save.data.stars[number] ?? 0, level: app.level(number), hat: LFPrefs.hat(save, isPass: app.money.isPass)) {
                                    tap(number, current: current)
                                }
                                .id(number)
                                if (number - 1) % 50 == 0 {
                                    LFWorldSign(world: (number - 1) / 50 + 1)
                                        .frame(height: LFMapView.signHeight)
                                        .id(-number)
                                }
                            }
                            Color.clear.frame(height: LFLayout.tabBarHeight + 60)
                        }
                        .scrollTargetLayout()
                    }
                    .scrollPosition(id: $topRow)
                    .onAppear {
                        guard !didScroll else { return }
                        didScroll = true
                        let target = min(app.levelCount, app.launch.level ?? current)
                        world = app.level(target)?.world ?? 1
                        DispatchQueue.main.async {
                            proxy.scrollTo(target, anchor: UnitPoint(x: 0.5, y: 0.56))
                        }
                    }
                }
                HStack {
                    LFCoinPill(coins: economy.coins) { app.tapFeedback(); app.open(.shop) }
                    Spacer()
                    LFRoundButton(glyph: .gear, label: L("set.title"), id: "button.settings") {
                        app.tapFeedback()
                        app.sheet = .settings
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 4)
            }
        }
        .onChange(of: topRow) { _, row in
            guard let row = row else { return }
            // The level near the middle of the screen decides the world.
            let middle = max(1, abs(row) - 4)
            let newWorld = min(6, (middle - 1) / 50 + 1)
            if newWorld != world { world = newWorld }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.map")
    }

    private func tap(_ number: Int, current: Int) {
        app.tapFeedback()
        if number > current {
            app.say(L("map.locked", ["n": current]))
            return
        }
        app.play(level: number)
    }

    /// X position of a pad: the sine path of the prototype.
    static func x(_ number: Int, width: CGFloat) -> CGFloat {
        return width / 2 + CGFloat(sin(Double(number) * 0.72)) * width * 0.30
    }
}

private struct LFMapRow: View {
    let number: Int
    let width: CGFloat
    let current: Int
    let stars: Int
    let level: FrogLevel?
    let hat: String
    let action: () -> Void

    private static let props = ["prop_cattail", "prop_lollipop", "prop_mushroom", "prop_coral", "prop_moonflower", "prop_island"]

    var body: some View {
        let step = LFMapView.step
        let x = LFMapView.x(number, width: width)
        let isLocked = number > current
        let isCurrent = number == current
        let hard = level?.hard
        ZStack(alignment: .topLeading) {
            // Dotted path down to the level below, inside the same world.
            if number > 1, (number - 1) % 50 != 0 {
                Path { path in
                    path.move(to: CGPoint(x: x, y: step / 2))
                    path.addLine(to: CGPoint(x: LFMapView.x(number - 1, width: width), y: step * 1.5))
                }
                .stroke(Color(lfHex: 0xFFF6D0), style: StrokeStyle(lineWidth: 9, lineCap: .round, dash: [0, 21]))
                .shadow(color: Color(lfHex: 0x082846, alpha: 0.35), radius: 0, y: 3)
                .accessibilityHidden(true)
            }
            // Decoration beside every fourth pad.
            if number % 4 == 2 {
                let left = x > width / 2
                let isProp = number % 8 == 2
                let size: CGFloat = isProp ? 104 : 62
                Image(isProp ? LFMapRow.props[max(0, min(5, (level?.world ?? 1) - 1))] : "lotus")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size)
                    .scaleEffect(x: left ? 1 : -1)
                    .position(x: left ? 46 : width - 46, y: step / 2 - 4)
                    .accessibilityHidden(true)
            }
            Button(action: action) {
                ZStack {
                    Image(hard != nil ? "pad_hard" : "pad")
                        .resizable()
                        .scaledToFit()
                        // Both sides: with the width alone the 62 pt row squeezed the picture to 62 pt (R01 B-028).
                        .frame(width: 100, height: 100)
                        .offset(y: 13)
                        .saturation(isLocked ? 0.5 : 1)
                        .brightness(isLocked ? -0.12 : 0)
                    Text("\(number)")
                        .font(LF.font(isCurrent ? 26 : 24))
                        .foregroundStyle(isLocked ? Color(lfHex: 0xEEF3FA) : Color.white)
                        .lfStroke(isLocked ? Color(lfHex: 0x33415A) : (hard != nil ? Color(lfHex: 0x5A1466) : Color(lfHex: 0x11502A)), width: 2.5)
                        .offset(y: isCurrent ? 10 : -5)
                    if stars > 0 {
                        HStack(spacing: -4) {
                            ForEach(1...3, id: \.self) { index in
                                Image(index <= stars ? "star" : "star_empty").resizable().scaledToFit().frame(width: 24)
                            }
                        }
                        .offset(y: 27)
                    }
                    if let hard = hard, isLocked {
                        Text(L(hard == .superHard ? "play.super" : "play.hard"))
                            .font(LF.font(13))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 8)
                            .background(Capsule().fill(hard == .superHard ? LF.red : Color(lfHex: 0xA81FB8)))
                            .overlay(Capsule().strokeBorder(Color.white, lineWidth: 2))
                            .offset(y: -40)
                    }
                }
                .frame(width: 84, height: 62)
                .contentShape(Rectangle())
            }
            .buttonStyle(LFPressStyle())
            .overlay(alignment: .top) {
                if isCurrent {
                    LFFrogWithHat(frog: "gus_wave", hat: hat, size: 104)
                        .offset(y: -80)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .position(x: x, y: step / 2)
            .accessibilityLabel(isLocked ? L("a11y.pad.locked", ["n": number]) : L("a11y.pad.level", ["n": number, "s": stars]))
            .accessibilityIdentifier("pad.\(number)")
        }
        .frame(width: width, height: step)
        .zIndex(isCurrent ? 2 : 0)
    }
}

private struct LFWorldSign: View {
    let world: Int

    var body: some View {
        VStack(spacing: 0) {
            Text("\((world - 1) * 50 + 1) - \(world * 50)")
                .font(LF.font(15))
            Text(L("world.\(world)"))
                .font(LF.font(25))
        }
        .foregroundStyle(Color.white)
        .lfStroke(Color(lfHex: 0x6B3C08), width: 2.5)
        .padding(.horizontal, 30)
        .padding(.top, 8)
        .padding(.bottom, 9)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(colors: [Color(lfHex: 0xF3C65A), Color(lfHex: 0xB9761E)], startPoint: .top, endPoint: .bottom))
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(lfHex: 0x7A4A12)).offset(y: 5))
                .shadow(color: Color(lfHex: 0x001428, alpha: 0.35), radius: 10, y: 12)
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
