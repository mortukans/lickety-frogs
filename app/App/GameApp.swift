import SwiftUI

/// The app. The screens live in App/Screens (LFRootView and friends); the play field is FrogBoard.
/// Launch arguments: docs/LAUNCH-ARGS.md.
@main
struct GameApp: App {
    @StateObject private var boot = LFBoot()

    var body: some Scene {
        WindowGroup {
            LFBootView(boot: boot)
                .preferredColorScheme(.light)
                .statusBarHidden()
        }
    }
}

/// Reads the big files away from the main thread while the splash is already on screen, then builds the app (R01-06).
@MainActor
final class LFBoot: ObservableObject {
    /// The splash stays at least this long, and never longer than loading takes.
    static let shortest = 1.2

    @Published private(set) var app: LFApp?
    @Published private(set) var showsSplash = true
    @Published private(set) var isSplashFading = false
    private var isRunning = false

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        let began = Date()
        let launch = LFLaunch.current
        let (levels, pictures) = await Task.detached(priority: .userInitiated) { LFBoot.readFiles() }.value
        let services = GameServices(mode: launch.isPreview ? .preview : .live, gameSounds: SoundName.lickety)
        if launch.isOffline {
            services.store.isOffline = true
            (services.director.ads as? MockAdsManager)?.isAdAvailable = false
        }
        #if DEBUG
        TestHooks.apply(to: services)
        #endif
        let money = MoneyFlow(services: services, levels: levels, pictures: pictures)
        let app = LFApp(services: services, money: money, levels: levels, pictures: pictures, launch: launch) { session, isPaused, onPause in
            AnyView(FrogBoard(session: session, isPaused: isPaused, levels: levels, pictures: pictures, onPause: onPause))
        }
        _ = PlayArt.shared   // the play field's pictures: made behind the splash, not when the first level opens
        let isRouted = app.routeForLaunch()
        self.app = app
        if launch.screen == "splash" { return }   // stays, for screenshots
        if !isRouted {
            let left = LFBoot.shortest - Date().timeIntervalSince(began)
            if left > 0, !launch.skipSplash { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
            app.splashFinished()
        }
        isSplashFading = true
        try? await Task.sleep(nanoseconds: 220_000_000)
        showsSplash = false
    }

    nonisolated private static func readFiles() -> ([FrogLevel], [Picture]) {
        var levels: [FrogLevel] = []
        do {
            levels = try LevelStore<FrogLevel>().levels
        } catch {
            assertionFailure("levels.json: \(error)")
        }
        var pictures: [Picture] = []
        if let url = Bundle.main.url(forResource: "pictures", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            pictures = Picture.parse(text)
        } else {
            assertionFailure("pictures.txt is missing")
        }
        return (levels, pictures)
    }
}

struct LFBootView: View {
    @ObservedObject var boot: LFBoot

    var body: some View {
        ZStack {
            LF.pondBlue.ignoresSafeArea()
            if let app = boot.app {
                LFRootView(app: app)
            }
            if boot.showsSplash {
                // Fades by its own opacity and is then taken away without a transition: a removal transition can
                // hang for good while something inside repeats forever (Gus breathes).
                LFSplashView()
                    .opacity(boot.isSplashFading ? 0 : 1)
                    .animation(.easeOut(duration: 0.2), value: boot.isSplashFading)
                    .allowsHitTesting(!boot.isSplashFading)
                    .transition(.identity)
                    .zIndex(1)
            }
        }
        .task { await boot.run() }
    }
}
