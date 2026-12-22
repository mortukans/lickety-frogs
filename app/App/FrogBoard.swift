import SpriteKit
import SwiftUI

extension SoundName {
    static let hop = SoundName("hop")
    static let splash = SoundName("splash")
    static let tongueFlick = SoundName("tongue_flick")
    static let burp = SoundName("burp")
    static let ribbit = SoundName("ribbit")
    static let iceCrack = SoundName("ice_crack")
    /// candy_pop_1 to candy_pop_5 rise in pitch. Play them in order inside one run and stay on the fifth.
    static func candyPop(run: Int) -> SoundName { return SoundName("candy_pop_\(min(5, 1 + max(0, run - 1) / 10))") }

    static let lickety: [SoundName] = [.hop, .splash, .tongueFlick, .burp, .ribbit, .iceCrack]
        + (1...5).map { SoundName("candy_pop_\($0)") }
}

/// Connects the scene with sound, vibration, boosters and PlaySession.
@MainActor
final class FrogBoardModel: ObservableObject, FrogSceneHost {
    let scene: FrogScene
    @Published var hintLine: Int?
    @Published var blockedReason: HopBlock?
    @Published var progress = 0.0

    private let session: PlaySession
    private weak var services: GameServices?
    private var boostersUsed = 0
    private var rescues = 0
    private var lastPopAt = Date.distantPast

    init(session: PlaySession) {
        self.session = session
        scene = FrogScene(size: CGSize(width: 390, height: 600))
        scene.scaleMode = .resizeFill
        scene.host = self
    }

    func start(services: GameServices, levels: [FrogLevel], pictures: [Picture]) {
        guard self.services == nil else { return }
        self.services = services
        scene.numberFontName = FontRegistry.postScriptName(file: "baloo-2-800")
        switch session.mode {
        case .journey:
            guard levels.indices.contains(session.level - 1) else { return }
            scene.load(levels[session.level - 1].definition)
        case .daily:
            let day = PictureGenerator.dayNumber()
            Task {
                let made = await Task.detached(priority: .userInitiated) {
                    PictureGenerator.daily(pictures, day: day)
                }.value
                scene.load(made.definition)
            }
        case .endless:
            // M6: load wave 0 here, call PictureGenerator.append when fewer than 5 rows are left, score 10 per candy.
            let first = PictureGenerator.wave(pictures, seed: Int(session.seed % 99_991), number: 0)
            scene.load(LevelDefinition(grid: first.grid, queues: first.lines.map { line in
                line.map { $0.text }.joined(separator: " ")
            }))
        }
    }

    // MARK: Boosters

    func use(_ booster: FrogBooster) {
        guard let services = services else { return }
        switch booster {
        case .hint:
            Task {
                guard let line = await scene.findHint() else { return }   // costs nothing when there is no way through
                guard services.economy.useHint(level: session.level, isPass: services.store.isPass) != nil else { return }
                boostersUsed += 1
                hintLine = line
                services.audio.play(.hint)
            }
        case .pad:
            guard services.economy.count(of: booster.rawValue) > 0, scene.useExtraPad() else { return }
            spend(booster)
        case .shuffle:
            guard services.economy.count(of: booster.rawValue) > 0,
                  scene.useShuffle(seed: UInt32.random(in: 1...65_535)) else { return }
            spend(booster)
        case .lick:
            // M4: take the booster only after a frog was chosen, and cancel when the tap is outside the pads.
            guard services.economy.count(of: booster.rawValue) > 0 else { return }
            scene.isChoosingBigLick = true
            spend(booster)
        }
    }

    private func spend(_ booster: FrogBooster) {
        services?.economy.useBooster(booster.rawValue, level: session.level)
        boostersUsed += 1
    }

    func rescue() {
        rescues += 1
        scene.rescue()
    }

    // MARK: FrogSceneHost

    func sceneDidHop() {
        session.reportMove()
        hintLine = nil
        blockedReason = nil
        services?.audio.play(.hop)
        services?.haptics.tap()
    }

    func sceneDidLand() {
        services?.audio.play(.splash, volume: 0.45)
        services?.haptics.thump()
    }

    func sceneDidLick(_ kind: LickKind, run: Int) {
        guard let audio = services?.audio else { return }
        switch kind {
        case .eat:
            // At full speed the ear only needs about 12 pops a second.
            if Date().timeIntervalSince(lastPopAt) > 0.08 {
                lastPopAt = Date()
                audio.play(.candyPop(run: run), volume: 0.7)
            }
        case .ice: audio.play(.iceCrack, volume: 0.7)
        case .gold: audio.play(.coin, volume: 0.7)
        case .key: audio.play(.unlock, volume: 0.75)
        }
        if let step = FrogTiming.comboSteps.firstIndex(of: run) {
            audio.play(.combo(step + 1), volume: 0.7)
            services?.haptics.thump()
        }
    }

    func sceneDidFillFrog() { services?.audio.play(.burp, volume: 0.65) }
    func sceneDidLoseSnail() { services?.audio.play(.unlock, volume: 0.6) }

    func sceneWasBlocked(_ reason: HopBlock) {
        blockedReason = reason
        services?.audio.play(.ribbit, volume: 0.65)
        services?.haptics.tick()
    }

    func sceneDidProgress(_ share: Double) { progress = share }

    func sceneDidWin(goldCandies: Int) {
        services?.economy.addCoins(goldCandies * 5, source: "gold_candy")
        session.reportWin(stars: rescues > 0 ? 1 : (boostersUsed > 0 ? 2 : 3))
    }

    func sceneIsStuck() {
        services?.haptics.mistake()
        session.reportFail()
    }
}

struct FrogBoard: View {
    @EnvironmentObject private var services: GameServices
    @StateObject private var model: FrogBoardModel
    @ObservedObject private var session: PlaySession
    private let isPaused: Bool
    private let levels: [FrogLevel]
    private let pictures: [Picture]

    init(session: PlaySession, isPaused: Bool, levels: [FrogLevel], pictures: [Picture]) {
        _model = StateObject(wrappedValue: FrogBoardModel(session: session))
        _session = ObservedObject(wrappedValue: session)
        self.isPaused = isPaused
        self.levels = levels
        self.pictures = pictures
    }

    var body: some View {
        VStack(spacing: 6) {
            SpriteView(scene: model.scene, isPaused: isPaused, options: [.allowsTransparency])
            HStack(spacing: 14) {
                ForEach(FrogBooster.allCases) { booster in
                    Button {
                        model.use(booster)
                    } label: {
                        Image(booster.imageName)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 56, height: 56)
                    }
                    .accessibilityLabel(booster.rawValue)
                }
            }
            .frame(height: 60)
        }
        .onAppear { model.start(services: services, levels: levels, pictures: pictures) }
        .onChange(of: session.revives) { _, _ in model.rescue() }
    }
}
