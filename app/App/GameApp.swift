import SwiftUI

/// The app. The screens live in App/Screens (LFRootView and friends); the play field is FrogBoard.
/// Launch arguments: docs/LAUNCH-ARGS.md.
@main
struct GameApp: App {
    @StateObject private var services: GameServices
    @StateObject private var money: MoneyFlow
    @StateObject private var app: LFApp

    init() {
        let launch = LFLaunch.current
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
        let services = GameServices(mode: launch.isPreview ? .preview : .live, gameSounds: SoundName.lickety)
        let allLevels = levels
        let allPictures = pictures
        let money = MoneyFlow(services: services, levels: allLevels, pictures: allPictures)
        _services = StateObject(wrappedValue: services)
        _money = StateObject(wrappedValue: money)
        _app = StateObject(wrappedValue: LFApp(services: services, money: money, levels: allLevels, pictures: allPictures, launch: launch) { session, isPaused, onPause in
            AnyView(FrogBoard(session: session, isPaused: isPaused, levels: allLevels, pictures: allPictures, onPause: onPause))
        })
    }

    var body: some Scene {
        WindowGroup {
            LFRootView(app: app)
                .preferredColorScheme(.light)
                .statusBarHidden()
        }
    }
}
