import SwiftUI
import UIKit

/// Pictures drawn from a level's `grid`, cached, so the gallery scrolls without drawing again.
@MainActor
final class LFThumbnails {
    private let cache = NSCache<NSString, UIImage>()

    init() {
        cache.countLimit = 400
    }

    func image(key: String, grid: [String], cell: CGFloat) -> UIImage {
        let name = "\(key)@\(Int(cell))" as NSString
        if let found = cache.object(forKey: name) { return found }
        let made = LFThumbnails.draw(grid: grid, cell: cell)
        cache.setObject(made, forKey: name)
        return made
    }

    /// Same look as picCanvas in the prototype: rounded candy squares with a light stripe.
    nonisolated static func draw(grid: [String], cell: CGFloat) -> UIImage {
        let rows = grid.map { Array($0) }
        let columns = rows.map { $0.count }.max() ?? 1
        let size = CGSize(width: CGFloat(columns) * cell, height: CGFloat(rows.count) * cell)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let gc = context.cgContext
            UIColor(red: 0x1B / 255, green: 0x35 / 255, blue: 0x60 / 255, alpha: 1).setFill()
            gc.fill(CGRect(origin: .zero, size: size))
            for (y, row) in rows.enumerated() {
                for (x, char) in row.enumerated() {
                    let lower = Character(char.lowercased())
                    guard char != ".", let hex = LF.candyHex[lower] ?? LF.candyHex[char] else { continue }
                    let rect = CGRect(x: CGFloat(x) * cell + 0.5, y: CGFloat(y) * cell + 0.5, width: cell - 1, height: cell - 1)
                    UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                            blue: CGFloat(hex & 0xFF) / 255, alpha: 1).setFill()
                    UIBezierPath(roundedRect: rect, cornerRadius: cell * 0.26).fill()
                    UIColor(white: 1, alpha: 0.28).setFill()
                    gc.fill(CGRect(x: rect.minX + cell * 0.2, y: rect.minY + cell * 0.14, width: cell * 0.5, height: max(1, cell * 0.14)))
                }
            }
        }
    }
}

/// A picture in its golden frame (win screen, gallery card, daily).
struct LFFramedPicture: View {
    @EnvironmentObject private var app: LFApp
    let key: String
    let grid: [String]
    let width: CGFloat
    var padding: CGFloat = 9

    var body: some View {
        let columns = CGFloat(grid.first?.count ?? 1)
        let rows = CGFloat(max(1, grid.count))
        let cell = max(2, (width / columns).rounded(.down))
        Image(uiImage: app.thumbnails.image(key: key, grid: grid, cell: cell * 2))
            .resizable()
            .interpolation(.medium)
            .frame(width: cell * columns, height: cell * rows)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(LinearGradient(colors: [Color(lfHex: 0xF7D06A), Color(lfHex: 0xC98A24)], startPoint: .top, endPoint: .bottom))
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(lfHex: 0x8A5A12)).offset(y: 5))
                    .shadow(color: Color.black.opacity(0.28), radius: 10, y: 12)
            )
    }
}

/// Screen 20: 300 framed pictures by world.
struct LFGalleryView: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var save: SaveStore
    @State private var world: Int?

    var body: some View {
        let shown = world ?? (app.launch.world ?? app.currentWorld)
        let eaten = save.data.stars.keys.filter { $0 >= 1 && $0 <= app.levelCount }.count
        LFSheetScreen(title: L("gallery.title"), screenID: "screen.gallery") {
            Text(L("gallery.count", ["a": eaten, "b": app.levelCount]))
                .font(LF.font(17, 800))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Capsule().fill(LF.hud).overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 2)))
                .accessibilityIdentifier("gallery.count")
        } content: {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(1...6, id: \.self) { number in
                        let isOn = number == shown
                        Button {
                            app.tapFeedback()
                            world = number
                        } label: {
                            Text(L("world.\(number)"))
                                .font(LF.font(16, isOn ? 800 : 700))
                                .foregroundStyle(isOn ? Color.white : LF.inkSoft)
                                .lfStroke(isOn ? LFTone.green.stroke : Color.clear, width: isOn ? 1.5 : 0)
                                .padding(.horizontal, 15)
                                .frame(height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(isOn ? AnyShapeStyle(LinearGradient(colors: [LFTone.green.top, LFTone.green.bottom], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color.white))
                                        .background(RoundedRectangle(cornerRadius: 16).fill(isOn ? LFTone.green.lip : Color(lfHex: 0xE2D1A6)).offset(y: 3))
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? [.isSelected, .isButton] : .isButton)
                        .accessibilityIdentifier("gallery.world.\(number)")
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
            }
            .padding(.bottom, 8)

            if eaten == 0 {
                Text(L("gallery.empty"))
                    .font(LF.body(16, 600))
                    .foregroundStyle(LF.inkSoft)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 10)
                    .accessibilityIdentifier("gallery.empty")
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                ForEach(((shown - 1) * 50 + 1)...min(app.levelCount, shown * 50), id: \.self) { number in
                    LFGalleryCell(number: number, level: app.level(number), isEaten: save.data.stars[number] != nil) {
                        app.tapFeedback()
                        app.sheet = .picture(number)
                    }
                }
            }
        }
    }
}

private struct LFGalleryCell: View {
    @EnvironmentObject private var app: LFApp
    let number: Int
    let level: FrogLevel?
    let isEaten: Bool
    let action: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let inner = geometry.size.width - 12
            ZStack {
                if isEaten, let level = level {
                    let columns = CGFloat(level.grid.first?.count ?? 1)
                    let rows = CGFloat(max(1, level.grid.count))
                    let cell = max(1, min(inner / columns, (geometry.size.height - 12) / rows))
                    Image(uiImage: app.thumbnails.image(key: "L\(number)", grid: level.grid, cell: 8))
                        .resizable()
                        .interpolation(.medium)
                        .frame(width: cell * columns, height: cell * rows)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                } else {
                    VStack {
                        Spacer()
                        Text("?").font(LF.font(22)).foregroundStyle(Color(lfHex: 0x756540))
                        Spacer()
                        Text(L("common.level", ["n": number])).font(LF.font(13, 700)).foregroundStyle(Color(lfHex: 0x6B5B38))
                            .padding(.bottom, 4)
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .background(
                RoundedRectangle(cornerRadius: 13)
                    .fill(LinearGradient(colors: isEaten ? [Color(lfHex: 0xF7D06A), Color(lfHex: 0xC98A24)] : [Color(lfHex: 0xE9DFC6), Color(lfHex: 0xD3C39C)],
                                         startPoint: .top, endPoint: .bottom))
                    .background(RoundedRectangle(cornerRadius: 13).fill(isEaten ? Color(lfHex: 0x8A5A12) : Color(lfHex: 0xB5A47A)).offset(y: 3))
            )
        }
        .aspectRatio(0.88, contentMode: .fit)
        .contentShape(Rectangle())
        .onTapGesture { if isEaten { action() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isEaten ? (level?.title ?? L("common.level", ["n": number])) : L("gallery.locked", ["n": number]))
        .accessibilityAddTraits(isEaten ? .isButton : [])
        .accessibilityIdentifier("gallery.pic.\(number)")
    }
}

/// Large picture with Replay (gallery tap).
struct LFPictureCard: View {
    @EnvironmentObject private var app: LFApp
    let number: Int

    var body: some View {
        LFPopup {
            LFCard(title: app.level(number)?.title ?? L("common.level", ["n": number]), tone: .blue, close: { app.sheet = nil }) {
                if let level = app.level(number) {
                    LFFramedPicture(key: "L\(number)", grid: level.grid, width: 250)
                }
                Text(L("common.level", ["n": number]))
                    .font(LF.body(16, 600))
                    .foregroundStyle(LF.inkSoft)
                    .padding(.top, 12)
                    .padding(.bottom, 10)
                Button(L("gallery.replay")) {
                    app.tapFeedback()
                    app.play(level: number)
                }
                .lfButton(.green, .normal, wide: true)
                .accessibilityIdentifier("button.replay")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.picture")
    }
}

/// Title bar plus the cream sheet that the Gallery, Hats and Shop share.
struct LFSheetScreen<Trailing: View, Content: View>: View {
    let title: String
    let screenID: String
    let trailing: Trailing
    let content: Content

    init(title: String, screenID: String, @ViewBuilder trailing: () -> Trailing, @ViewBuilder content: () -> Content) {
        self.title = title
        self.screenID = screenID
        self.trailing = trailing()
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                LFTitle(text: title)
                Spacer()
                trailing
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    content
                }
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .padding(.bottom, LFLayout.tabBarHeight + 24)
            }
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
                    .fill(LinearGradient(colors: [LF.card, Color(lfHex: 0xF5E8CC)], startPoint: .top, endPoint: .bottom))
                    .shadow(color: Color(lfHex: 0x041832, alpha: 0.25), radius: 12, y: -8)
                    .ignoresSafeArea(edges: .bottom)
            )
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous))
            .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(screenID)
    }
}
