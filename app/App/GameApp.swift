import SwiftUI

/// Replaces App/GameApp.swift of the template. make-app.sh puts it in place.
@main
struct GameApp: App {
    @StateObject private var services = GameServices(
        mode: ProcessInfo.processInfo.arguments.contains("-preview") ? .preview : .live,
        gameSounds: SoundName.lickety
    )

    private let levels: [FrogLevel]
    private let pictures: [Picture]

    init() {
        do {
            levels = try LevelStore<FrogLevel>().levels
        } catch {
            assertionFailure("levels.json: \(error)")
            levels = []
        }
        if let url = Bundle.main.url(forResource: "pictures", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            pictures = Picture.parse(text)
        } else {
            assertionFailure("pictures.txt is missing")
            pictures = []
        }
    }

    var body: some Scene {
        WindowGroup {
            AppShell(services: services, title: "Lickety Frogs", levelCount: max(1, levels.count)) { session, isPaused in
                FrogBoard(session: session, isPaused: isPaused, levels: levels, pictures: pictures)
            }
            .preferredColorScheme(.light)
            .statusBarHidden()
        }
    }
}
