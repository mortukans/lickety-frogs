import SwiftUI

/// The whole app. GameApp puts this in the window.
struct LFRootView: View {
    @ObservedObject var app: LFApp
    @Environment(\.scenePhase) private var scenePhase
    @State private var routed = false

    var body: some View {
        ZStack {
            LF.pondBlue.ignoresSafeArea()
            switch app.route {
            case .splash:
                LFSplashView()
            case .tabs:
                LFTabsView()
            case .play(let run):
                LFPlayView(run: run)
                    .id(run.id)
            }
            LFPaywallLayer()
                .zIndex(20)
            if let toast = app.toast {
                LFToast(text: toast)
                    .allowsHitTesting(false)
                    .zIndex(30)
            }
            LFAdLayer()
                .zIndex(40)
        }
        .animation(.easeOut(duration: 0.2), value: app.toast)
        .environment(\.theme, app.services.theme)
        .environmentObject(app)
        .environmentObject(app.money)
        .environmentObject(app.services)
        .environmentObject(app.services.economy)
        .environmentObject(app.services.store)
        .environmentObject(app.services.director)
        .environmentObject(app.services.consent)
        .environmentObject(app.services.save)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onAppear {
            guard !routed else { return }
            routed = true
            _ = app.routeForLaunch()
        }
        .task {
            await app.services.start()
            app.money.start()
        }
        .onChange(of: scenePhase) { _, phase in
            app.services.scenePhaseChanged(to: phase)
        }
    }
}

/// The No-Ads Pass over everything while MoneyFlow asks for it (shop, home, hats, or by itself after the 3rd ad).
struct LFPaywallLayer: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var money: MoneyFlow

    var body: some View {
        ZStack {
            if money.paywallRequest != nil {
                LFPaywallView(plan: app.paywallPlan ?? "year")
                    .transition(.move(edge: .bottom))
            }
        }
        .animation(.easeOut(duration: 0.22), value: money.paywallRequest)
    }
}

// MARK: - Backgrounds

/// The world picture behind every screen: bg1 ... bg6. Cross-fades when the world changes.
struct LFBackground: View {
    let world: Int

    var body: some View {
        GeometryReader { geometry in
            Image("bg\(max(1, min(6, world)))")
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .id(world)
                .transition(.opacity)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: world)
        .accessibilityHidden(true)
    }
}

// MARK: - Splash

struct LFSplashView: View {
    @EnvironmentObject private var app: LFApp
    @State private var filled = false
    @State private var breathe = false

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            ZStack {
                LFBackground(world: 1)
                VStack(spacing: 0) {
                    Image("logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: geometry.size.width * 0.88)
                        .shadow(color: Color(lfHex: 0x041E3C, alpha: 0.35), radius: 10, y: 8)
                        .padding(.top, height * 0.12)
                        .accessibilityLabel(L("app.name"))
                    Image("gus_wave")
                        .resizable()
                        .scaledToFit()
                        .frame(width: geometry.size.width * 0.62)
                        .scaleEffect(x: breathe ? 1.022 : 1, y: breathe ? 0.972 : 1, anchor: .bottom)
                        .padding(.top, height * 0.05)
                        .accessibilityLabel(L("a11y.gus"))
                    Spacer()
                    ZStack(alignment: .leading) {
                        Capsule().fill(LF.hud)
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 2))
                        Capsule()
                            .fill(LinearGradient(colors: [Color(lfHex: 0xFF9ABC), Color(lfHex: 0xF0407C)], startPoint: .top, endPoint: .bottom))
                            .frame(width: filled ? geometry.size.width * 0.62 - 8 : 0)
                            .padding(4)
                    }
                    .frame(width: geometry.size.width * 0.62, height: 22)
                    .accessibilityHidden(true)
                    Text(L("splash.loading"))
                        .font(LF.font(17, 600))
                        .foregroundStyle(Color.white)
                        .shadow(color: Color(lfHex: 0x001E32, alpha: 0.7), radius: 4, y: 2)
                        .padding(.top, 14)
                        .padding(.bottom, 26)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.splash")
        .task {
            withAnimation(.easeOut(duration: 1.5)) { filled = true }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { breathe = true }
            // 1.7 s at most, never an ad here.
            try? await Task.sleep(nanoseconds: 1_700_000_000)
            if Task.isCancelled || app.launch.screen == "splash" { return }
            guard case .splash = app.route else { return }
            app.splashFinished()
        }
    }
}

// MARK: - Tabs

struct LFTabsView: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var save: SaveStore
    @State private var mapWorld = 1

    var body: some View {
        ZStack(alignment: .bottom) {
            LFBackground(world: app.tab == .map ? mapWorld : app.currentWorld)
            Group {
                switch app.tab {
                case .home: LFHomeView()
                case .map: LFMapView(world: $mapWorld)
                case .gallery: LFGalleryView()
                case .hats: LFHatsView()
                case .shop: LFShopView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            LFTabBar()
            if let sheet = app.sheet {
                sheetView(sheet)
                    .zIndex(10)
            }
        }
        .animation(.easeOut(duration: 0.18), value: app.sheet)
        .onAppear { mapWorld = app.currentWorld }
    }

    @ViewBuilder
    private func sheetView(_ sheet: LFSheet) -> some View {
        switch sheet {
        case .settings: LFSettingsCard()
        case .daily: LFDailyCard()
        case .rain: LFRainStartCard()
        case .gift(let gift): LFGiftCard(gift: gift)
        case .picture(let number): LFPictureCard(number: number)
        case .finale: LFFinaleCard()
        }
    }
}

struct LFTabBar: View {
    @EnvironmentObject private var app: LFApp

    var body: some View {
        HStack(spacing: 0) {
            ForEach(LFTab.allCases) { tab in
                let isOn = app.tab == tab
                Button {
                    guard app.tab != tab else { return }
                    app.tapFeedback()
                    app.open(tab)
                } label: {
                    VStack(spacing: 2) {
                        ZStack {
                            if isOn {
                                Ellipse()
                                    .fill(RadialGradient(colors: [Color(lfHex: 0xD3F5B8), Color(lfHex: 0xD3F5B8, alpha: 0)], center: .center, startRadius: 2, endRadius: 30))
                                    .frame(width: 62, height: 52)
                            }
                            Image(tab.icon)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 38)
                                .saturation(isOn ? 1 : 0.75)
                                .scaleEffect(isOn ? 1.22 : 1)
                                .offset(y: isOn ? -6 : 0)
                        }
                        .frame(height: 42)
                        Text(tab.title)
                            .font(LF.font(14, isOn ? 800 : 700))
                            .foregroundStyle(isOn ? Color(lfHex: 0x14742C) : LF.inkSoft)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isOn ? [.isSelected, .isButton] : .isButton)
                .accessibilityIdentifier(tab.testID)
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isOn)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
                .fill(LinearGradient(colors: [Color(lfHex: 0xFFFDF6), Color(lfHex: 0xEFE3C6)], startPoint: .top, endPoint: .bottom))
                .shadow(color: Color(lfHex: 0x041832, alpha: 0.25), radius: 10, y: -6)
                .ignoresSafeArea(edges: .bottom)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabbar")
    }
}

/// Room the tab bar takes at the bottom of a tab screen.
enum LFLayout {
    static let tabBarHeight: CGFloat = 78
}

// MARK: - Ad placeholder (screen 36)

/// In -preview the mock ads show nothing, so this stands for them, as in the prototype.
struct LFAdLayer: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var director: AdDirector

    var body: some View {
        if app.showsAdPlaceholder || (app.launch.isPreview && director.isShowingAd) {
            ZStack(alignment: .topTrailing) {
                Color(lfHex: 0xE9ECF1).ignoresSafeArea()
                VStack(spacing: 6) {
                    Text(L("ad.title"))
                        .font(LF.font(27))
                        .foregroundStyle(Color(lfHex: 0x39424F))
                        .padding(16)
                        .frame(width: 270, height: 270)
                        .background(RoundedRectangle(cornerRadius: 26).fill(Color(lfHex: 0xF6F8FB)))
                        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Color(lfHex: 0x9AA5B5), style: StrokeStyle(lineWidth: 3, dash: [9, 7])))
                        .padding(.bottom, 8)
                    Text(L("ad.inter"))
                        .font(LF.body(18, 600))
                        .foregroundStyle(Color(lfHex: 0x39424F))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if app.showsAdPlaceholder {
                    Button(L("ad.close")) { app.showsAdPlaceholder = false }
                        .font(LF.font(17, 700))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 18)
                        .frame(height: 46)
                        .background(Capsule().fill(Color(lfHex: 0x39424F)))
                        .padding(.trailing, 14)
                        .padding(.top, 6)
                        .accessibilityIdentifier("button.closeAd")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("screen.ad")
        }
    }
}
