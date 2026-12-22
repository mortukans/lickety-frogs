import SpriteKit
import SwiftUI
import UIKit

/// What the board knows at the end of a level, for the end-of-level flow (gold candies, fail share, pads).
/// PlaySession only carries stars and score; screens read this when the report arrives.
struct PlayOutcome {
    var level: Int
    var mode: GameMode
    var stars: Int
    var stats: PlayStats
    var share: Double = 1
    var candiesLeft: Int = 0

    var goldCandies: Int { return stats.gold }

    @MainActor static var last: PlayOutcome?
}

/// Cards the board shows over the field. The scene is paused while one is open.
enum PlayCard: Equatable {
    case twist(String)
    case newBooster(FrogBooster)
    case offer(FrogBooster)
}

/// Connects the scene with sound, vibration, boosters, the save file and PlaySession.
@MainActor
final class FrogBoardModel: ObservableObject, FrogSceneHost {
    let scene: FrogScene
    @Published var progress = 0.0
    @Published var toast: String?
    @Published var card: PlayCard?
    @Published var isSelecting = false
    @Published var laneFrames: [CGRect] = []
    @Published var padFrames: [CGRect] = []
    @Published private(set) var title = ""
    @Published private(set) var world = 1 { didSet { placeBackdrop() } }
    /// Where the field and the pond picture are, both in the board's own space.
    var fieldFrame = CGRect.zero { didSet { placeBackdrop() } }
    var backdropFrame = CGRect.zero { didSet { placeBackdrop() } }
    @Published private(set) var isBusyWithSolver = false

    let session: PlaySession
    private weak var services: GameServices?
    private var sound: PlaySoundPlayer?
    private var haptics = PlayHaptics()
    private var toastTask: Task<Void, Never>?
    private var level: FrogLevel?

    static let seenKey = "lickety.seen"

    init(session: PlaySession) {
        self.session = session
        scene = FrogScene(size: CGSize(width: 390, height: 600))
        scene.scaleMode = .resizeFill
        scene.host = self
    }

    var backdropName: String { return "bg\(world)" }

    /// Same maths as `scaledToFill` in the view's background: the picture covers the board and is centered on it.
    private func placeBackdrop() {
        guard fieldFrame.width > 1, backdropFrame.width > 1, let image = UIImage(named: backdropName) else { return }
        scene.size = fieldFrame.size
        let scale = max(backdropFrame.width / image.size.width, backdropFrame.height / image.size.height)
        let width = image.size.width * scale, height = image.size.height * scale
        scene.setBackdrop(image, rect: CGRect(x: backdropFrame.midX - width / 2 - fieldFrame.minX,
                                              y: backdropFrame.midY - height / 2 - fieldFrame.minY,
                                              width: width, height: height))
    }

    var isNoIntro: Bool { return ProcessInfo.processInfo.arguments.contains("-nointro") }

    func start(services: GameServices, levels: [FrogLevel], pictures: [Picture]) {
        guard self.services == nil else { return }
        self.services = services
        sound = PlaySoundPlayer(audio: services.audio)
        haptics = PlayHaptics(haptics: services.haptics)
        scene.numberFontName = FontRegistry.postScriptName(file: "baloo-2-800")
        applyPrefs()
        switch session.mode {
        case .journey:
            var number = session.level
            #if DEBUG
            // Screenshots before the shell can open a level directly: `-boardLevel 52`.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-boardLevel"), i + 1 < args.count, let n = Int(args[i + 1]) { number = n }
            #endif
            guard levels.indices.contains(number - 1) else { return }
            let level = levels[number - 1]
            self.level = level
            world = max(1, min(6, level.world))
            title = PlayText.t("common.level", n: number)
            if let tag = level.hard {
                title += " · " + PlayText.t(tag == .superHard ? "play.super" : "play.hard")
            }
            scene.load(level.definition, mode: .journey)
            showIntroCards(level)
            updateGuide()
        case .daily:
            title = PlayText.t("play.daily")
            let day = PictureGenerator.dayNumber()
            Task {
                let made = await Task.detached(priority: .userInitiated) {
                    PictureGenerator.daily(pictures, day: day)
                }.value
                scene.load(made.definition, mode: .daily)
            }
        case .endless:
            // Candy Rain belongs to the money agent (app/App/Modes). Wave 0 keeps the board playable meanwhile.
            title = PlayText.t("play.rain")
            let first = PictureGenerator.wave(pictures, seed: Int(session.seed % 99_991), number: 0)
            scene.load(LevelDefinition(grid: first.grid, queues: first.lines.map { line in
                line.map { $0.text }.joined(separator: " ")
            }), mode: .endless)
        }
    }

    // MARK: Cards (twist card once per twist, new booster with 2 free pieces)

    private func seen() -> Set<String> {
        guard let data = services?.save.data.blobs[FrogBoardModel.seenKey],
              let list = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return Set(list)
    }

    private func markSeen(_ key: String) {
        var all = seen()
        all.insert(key)
        guard let data = try? JSONEncoder().encode(Array(all).sorted()) else { return }
        services?.save.update { $0.blobs[FrogBoardModel.seenKey] = data }
    }

    private func showIntroCards(_ level: FrogLevel) {
        guard let services = services else { return }
        let seen = self.seen()
        if let intro = level.intro, !seen.contains("t_" + intro) {
            markSeen("t_" + intro)
            if !isNoIntro { card = .twist(intro) }
            return
        }
        // The "new booster" card and its 2 free pieces: MoneyFlow.grantUnlockPiecesIfDue (money), shown by
        // `showNewBooster` when screens pass it in. Not granted here, so nothing is paid twice.
        _ = services
    }

    /// Screens call this after `money.grantUnlockPiecesIfDue(level:)` returned a booster.
    func showNewBooster(_ booster: FrogBooster) {
        if !isNoIntro { card = .newBooster(booster) }
    }

    func price(_ booster: FrogBooster) -> Int {
        return services?.config.values.game.boosterPrices[booster.rawValue] ?? booster.price
    }

    func opensAt(_ booster: FrogBooster) -> Int {
        return services?.config.values.game.boosterOpensAtLevel[booster.rawValue] ?? booster.opensAtLevel
    }

    /// Settings of the player (LFPrefs, blob `lf.prefs`): worn or tried hat, Calm motion, Bold candy shapes.
    /// Read at the start and each time the board comes back from a pause, a card or the settings.
    func applyPrefs() {
        guard let save = services?.save else { return }
        let prefs = LFPrefs.read(save)
        scene.isCalm = UIAccessibility.isReduceMotionEnabled || prefs.calmMotion
        let hat = LFPrefs.hat(save)
        // An unknown id would show SpriteKit's missing-texture cross: no hat then.
        scene.hatName = !hat.isEmpty && UIImage(named: "hat_" + hat) != nil ? hat : ""
        if PlayArt.shared.isBold != prefs.boldCandy {
            PlayArt.shared.isBold = prefs.boldCandy
            scene.refreshCandyTextures()
        }
    }

    func closeCard() {
        card = nil
        services?.audio.play(.button, volume: 0.55)
    }

    // MARK: Boosters

    func isLocked(_ booster: FrogBooster) -> Bool {
        guard session.mode == .journey, let services = services else { return false }
        let reached = services.save.data.highestLevelFinished + 1
        return reached < opensAt(booster) && session.level < opensAt(booster)
    }

    var showsBoosters: Bool {
        return session.mode != .journey || session.level >= opensAt(.hint)
            || (services?.save.data.highestLevelFinished ?? 0) + 1 >= opensAt(.hint)
    }

    func count(_ booster: FrogBooster) -> Int {
        guard let services = services else { return 0 }
        var n = services.economy.count(of: booster.rawValue)
        if booster == .hint { n += services.economy.freeHintsLeft(isPass: services.store.isPass) }
        return n
    }

    func use(_ booster: FrogBooster) {
        guard let services = services, !scene.isOver else { return }
        services.audio.play(.button, volume: 0.55)
        haptics.fire(.light)
        if isLocked(booster) {
            show("common.locked", n: opensAt(booster))
            return
        }
        if count(booster) <= 0 {
            card = .offer(booster)
            services.audio.play(.popup, volume: 0.55)
            return
        }
        switch booster {
        case .hint:
            guard !scene.hasLicksInFlight, !isBusyWithSolver, let snap = scene.snapshot() else { return }
            isBusyWithSolver = true
            Task {
                let line = await Task.detached(priority: .userInitiated) {
                    FrogEngine.solve(snap.definition, snap.state, maxNodes: 12_000)?.first
                }.value
                isBusyWithSolver = false
                guard let line = line else {
                    show("play.nohint")   // costs nothing when there is no way through
                    return
                }
                guard scene.isCurrent(snap.version),
                      services.economy.useHint(level: session.level, isPass: services.store.isPass) != nil,
                      scene.showHint(line: line, version: snap.version) else { return }
                scene.countBooster()
                sound?.play(.hint)
                objectWillChange.send()
            }
        case .pad:
            guard scene.addPad() else { return }
            services.economy.useBooster(booster.rawValue, level: session.level)
            objectWillChange.send()
        case .shuffle:
            guard !scene.hasLicksInFlight, !isBusyWithSolver, let snap = scene.snapshot() else { return }
            isBusyWithSolver = true
            let seed = UInt32.random(in: 1...65_535)
            Task {
                let made = await Task.detached(priority: .userInitiated) {
                    FrogEngine.shuffle(snap.definition, snap.state, seed: seed)
                }.value
                isBusyWithSolver = false
                guard let made = made, scene.applyShuffle(made.0, made.1, version: snap.version) else { return }
                services.economy.useBooster(booster.rawValue, level: session.level)
                objectWillChange.send()
            }
        case .lick:
            if scene.isSelecting {
                scene.setSelect(false)
            } else if !scene.hasFrogOnPad {
                show("play.bigempty")
            } else {
                scene.setSelect(true)
                show("play.bigpick")
            }
        }
    }

    /// "Free" on the offer card: a rewarded ad for one piece.
    func buyWithAd(_ booster: FrogBooster) {
        guard let services = services else { return }
        Task {
            let outcome = await services.watchRewarded(.booster)
            if case .earned = outcome {
                services.economy.addBooster(booster.rawValue, count: 1)
                card = nil
                objectWillChange.send()
            }
        }
    }

    func buyWithCoins(_ booster: FrogBooster) {
        guard let services = services else { return }
        if services.economy.spendCoins(price(booster), item: booster.rawValue) {
            services.economy.addBooster(booster.rawValue, count: 1)
            services.audio.play(.coin, volume: 0.7)
            card = nil
            objectWillChange.send()
        } else {
            show("common.nocoins")
        }
    }

    private func show(_ key: String, n: Int? = nil) {
        toast = n.map { PlayText.t(key, n: $0) } ?? PlayText.t(key)
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_700_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func rescue() {
        scene.rescue()
    }

    // MARK: FrogSceneHost

    func scenePlay(_ sound: PlaySound, volume: Float) { self.sound?.play(sound, volume: volume) }
    func sceneHaptic(_ kind: PlayHaptic) { haptics.fire(kind) }
    func sceneToast(_ key: String, n: Int?) { show(key, n: n) }

    func sceneDidMove(line: Int) {
        session.reportMove()
        refreshFrames()
        updateGuide()
    }

    /// Tutorial arrow (coach() in app.js): levels 1 and 2 follow the stored solution for the first taps,
    /// level 3 points once at a frog whose colour is not in the bottom row.
    private func updateGuide() {
        guard session.mode == .journey, let level = level, level.id <= 3 else {
            scene.guideLine = nil
            return
        }
        let taps = scene.stats.taps
        let solution = level.solution
        if level.id < 3 {
            scene.guideLine = taps < solution.count && taps < (level.id == 1 ? 4 : 3) ? solution[taps] : nil
        } else if taps == 0 {
            let d = scene.definition, s = scene.state
            scene.guideLine = d.lines.indices.first { line in
                guard let frog = FrogEngine.front(d, s, line) else { return false }
                return FrogEngine.matchCount(d, s, color: frog.color) == 0
            }
        } else {
            scene.guideLine = nil
        }
    }

    func sceneProgress(_ share: Double) { progress = share }

    func sceneSelecting(_ isOn: Bool) { isSelecting = isOn }

    func sceneBigLickDone() {
        services?.economy.useBooster(FrogBooster.lick.rawValue, level: session.level)
        objectWillChange.send()
    }

    func sceneLayoutChanged() {
        // Called while SpriteKit lays out inside a SwiftUI update: publish on the next turn.
        Task { @MainActor [weak self] in self?.refreshFrames() }
    }

    private func refreshFrames() {
        laneFrames = scene.laneFrames()
        padFrames = scene.padFrames()
    }

    func sceneDidWin(_ stats: PlayStats) {
        let stars = stats.revives > 0 ? 1 : (stats.boosters > 0 ? 2 : 3)
        // Gold coins are paid by MoneyFlow.levelEnded(.journeyWon(goldCandies:)); screens read PlayOutcome.last.
        PlayOutcome.last = PlayOutcome(level: session.level, mode: session.mode, stars: stars, stats: stats)
        session.reportWin(stars: stars, score: stats.score)
    }

    func sceneDidFail(_ stats: PlayStats, share: Double, left: Int) {
        PlayOutcome.last = PlayOutcome(level: session.level, mode: session.mode, stars: 0, stats: stats,
                                       share: share, candiesLeft: left)
        session.reportFail(score: stats.score)
    }
}

// MARK: - View

/// The play screen below the shell's banner: HUD, the SpriteKit field, the booster bar and the in-play cards.
struct FrogBoard: View {
    @EnvironmentObject private var services: GameServices
    @EnvironmentObject private var save: SaveStore
    @StateObject private var model: FrogBoardModel
    @ObservedObject private var session: PlaySession
    private let isPaused: Bool
    private let levels: [FrogLevel]
    private let pictures: [Picture]
    private let onPause: (() -> Void)?

    init(session: PlaySession, isPaused: Bool, levels: [FrogLevel], pictures: [Picture], onPause: (() -> Void)? = nil) {
        _model = StateObject(wrappedValue: FrogBoardModel(session: session))
        _session = ObservedObject(wrappedValue: session)
        self.isPaused = isPaused
        self.levels = levels
        self.pictures = pictures
        self.onPause = onPause
    }

    private static let space = "frogBoard"
    private static let fontName = FontRegistry.postScriptName(file: "baloo-2-800") ?? "Baloo2-ExtraBold"

    private func font(_ size: CGFloat) -> Font { return Font.custom(FrogBoard.fontName, fixedSize: size) }

    var body: some View {
        GeometryReader { proxy in
            let fullHeight = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom + 50
            let isTall = fullHeight >= 760
            VStack(spacing: 0) {
                hud
                    .frame(height: 50)
                    .padding(.horizontal, 12)
                    .padding(.top, isTall ? 4 : 2)
                field
                boosterBar
                    .frame(height: isTall ? 72 : 66)
            }
        }
        .background(
            GeometryReader { proxy in
                let frame = proxy.frame(in: .named(FrogBoard.space))
                Image(model.backdropName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .onAppear { model.backdropFrame = frame }
                    .onChange(of: frame) { _, frame in model.backdropFrame = frame }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        )
        .overlay { cardOverlay }
        .coordinateSpace(.named(FrogBoard.space))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("play.board")
        .onAppear { model.start(services: services, levels: levels, pictures: pictures) }
        .onChange(of: session.revives) { _, _ in model.rescue() }
        .onChange(of: isPaused) { _, paused in if !paused { model.applyPrefs() } }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.reduceMotionStatusDidChangeNotification)) { _ in
            model.applyPrefs()
        }
    }

    // MARK: HUD

    private var hud: some View {
        HStack(spacing: 10) {
            if let onPause = onPause {
                Button {
                    services.audio.play(.button, volume: 0.55)
                    onPause()
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(LinearGradient(colors: [PlayUI.hex("#5aa2d6"), PlayUI.hex("#2a6aa8")], startPoint: .top, endPoint: .bottom))
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2.5).fill(Color.white).frame(width: 7, height: 20)
                            RoundedRectangle(cornerRadius: 2.5).fill(Color.white).frame(width: 7, height: 20)
                        }
                    }
                    .frame(width: 50, height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PlayText.t("pause.title"))
                .accessibilityIdentifier("button.pause")
            }
            VStack(spacing: 4) {
                Text(model.title)
                    .font(font(19))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                GeometryReader { bar in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.black.opacity(0.35))
                        Capsule()
                            .fill(LinearGradient(colors: [PlayUI.hex("#ffd84a"), PlayUI.hex("#f7a50c")], startPoint: .top, endPoint: .bottom))
                            .frame(width: max(10, bar.size.width * CGFloat(model.progress)))
                    }
                }
                .frame(height: 9)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Capsule().fill(PlayUI.hud).overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1.5)))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("play.title")
            HStack(spacing: 6) {
                Image("coin").resizable().scaledToFit().frame(width: 30, height: 30)
                Text(save.data.coins, format: .number)
                    .font(font(20))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 10)
            .frame(minWidth: 96, maxHeight: .infinity)
            .background(Capsule().fill(PlayUI.hud).overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1.5)))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("play.coins")
        }
    }

    // MARK: Field

    private var field: some View {
        ZStack(alignment: .topLeading) {
            FrogSceneView(scene: model.scene, isPaused: isPaused || model.card != nil)
                .background(GeometryReader { proxy in
                    let frame = proxy.frame(in: .named(FrogBoard.space))
                    Color.clear
                        .onAppear { model.fieldFrame = frame }
                        .onChange(of: frame) { _, frame in model.fieldFrame = frame }
                })
            // One element per line and per pad for VoiceOver and the UI tests. Touches go through to the scene,
            // which acts on touch down.
            ForEach(Array(model.laneFrames.enumerated()), id: \.offset) { index, frame in
                Rectangle()
                    .fill(Color.white.opacity(0.001))
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel(model.scene.laneDescription(index))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("lane.\(index)")
                    .accessibilityAction { _ = model.scene.tapLine(index) }
            }
            ForEach(Array(model.padFrames.enumerated()), id: \.offset) { index, frame in
                Rectangle()
                    .fill(Color.white.opacity(0.001))
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel(model.scene.padDescription(index))
                    .accessibilityIdentifier("pad.\(index)")
                    .accessibilityAction { if model.isSelecting { _ = model.scene.useBigLick(pad: index, isFree: false) } }
            }
            if let toast = model.toast {
                Text(toast)
                    .font(font(17))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(PlayUI.hud))
                    .frame(maxWidth: .infinity)
                    .padding(.top, max(0, model.scene.layout.baseY + 18))
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .accessibilityIdentifier("play.toast")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    // MARK: Boosters

    private var boosterBar: some View {
        HStack(spacing: 14) {
            ForEach(FrogBooster.allCases) { booster in
                Button {
                    model.use(booster)
                } label: {
                    boosterLabel(booster)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PlayText.t("boost." + booster.rawValue))
                .accessibilityValue("\(model.count(booster))")
                .accessibilityIdentifier("booster.\(booster.rawValue)")
            }
        }
        .padding(.bottom, 8)
        .opacity(model.showsBoosters ? 1 : 0)
        .allowsHitTesting(model.showsBoosters)
        .accessibilityHidden(!model.showsBoosters)
    }

    private func boosterLabel(_ booster: FrogBooster) -> some View {
        let locked = model.isLocked(booster)
        let count = model.count(booster)
        let selected = booster == .lick && model.isSelecting
        _ = save.data.boosters   // redraw when the save changes
        return ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Color.white, PlayUI.hex("#dfeaf6")], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? PlayUI.hex("#ffd23a") : Color.white.opacity(0.6), lineWidth: selected ? 4 : 1))
                .frame(width: 60, height: 56)
                .overlay(Image(booster.imageName).resizable().scaledToFit().padding(5).opacity(locked ? 0.45 : 1))
            ZStack {
                Circle().fill(Color.white).frame(width: 28, height: 28)
                Circle()
                    .fill(LinearGradient(colors: locked ? [PlayUI.hex("#9aa3bd"), PlayUI.hex("#5d6680")]
                                         : (count > 0 ? [PlayUI.hex("#4a8dff"), PlayUI.hex("#1c4fd0")]
                                            : [PlayUI.hex("#5fd64c"), PlayUI.hex("#22963a")]),
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 24, height: 24)
                Text(verbatim: locked ? String(model.opensAt(booster)) : (count > 0 ? String(count) : "+"))
                    .font(font(14))
                    .foregroundStyle(Color.white)
            }
            .offset(x: 8, y: 6)
        }
        .frame(width: 68, height: 62)
    }

    // MARK: Cards

    @ViewBuilder
    private var cardOverlay: some View {
        if let card = model.card {
            ZStack {
                Color(red: 8 / 255, green: 18 / 255, blue: 52 / 255).opacity(0.66).ignoresSafeArea()
                PlayCardView(card: card, fontName: FrogBoard.fontName, model: model)
                    .padding(.horizontal, 26)
            }
            .transition(.opacity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(cardID(card))
        }
    }

    private func cardID(_ card: PlayCard) -> String {
        switch card {
        case .twist: return "screen.twist"
        case .newBooster: return "screen.unlock"
        case .offer: return "screen.booster"
        }
    }
}

enum PlayUI {
    static let hud = Color(red: 10 / 255, green: 28 / 255, blue: 62 / 255).opacity(0.72)
    static let card = hex("#fffaf0")
    static let ink = hex("#2d1f45")

    static func hex(_ text: String) -> Color { return Color(uiColor: PlayColor.hex(text)) }
}

/// The small cards of the play screen, in the look of 06_SCREENS (26_booster_offer, 27_booster_unlocked, 29 to 35).
/// Screens may restyle them; the actions live in FrogBoardModel.
struct PlayCardView: View {
    let card: PlayCard
    let fontName: String
    @ObservedObject var model: FrogBoardModel

    private func font(_ size: CGFloat) -> Font { return Font.custom(fontName, size: size) }

    var body: some View {
        VStack(spacing: 14) {
            Image(imageName)
                .resizable()
                .scaledToFit()
                .frame(height: 128)
                .padding(.top, 34)
            Text(name)
                .font(font(25))
                .foregroundStyle(PlayUI.ink)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(font(19))
                .foregroundStyle(PlayUI.ink.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            buttons
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 22)
        .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(PlayUI.card)
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(PlayUI.hex("#f0dfb4"), lineWidth: 3)))
        .overlay(alignment: .top) {
            Text(header)
                .font(font(26))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 22)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Capsule().fill(LinearGradient(colors: headerColors, startPoint: .top, endPoint: .bottom)))
                .padding(.horizontal, 30)
                .offset(y: -27)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch card {
        case .twist, .newBooster:
            Button { model.closeCard() } label: {
                pill(PlayText.t("common.gotit"), colors: [PlayUI.hex("#5fd64c"), PlayUI.hex("#22963a")])
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("button.gotit")
        case .offer(let booster):
            HStack(spacing: 12) {
                Button { model.buyWithAd(booster) } label: {
                    pill(PlayText.t("common.free"), colors: [PlayUI.hex("#ff7fa8"), PlayUI.hex("#df2566")], play: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("button.free")
                Button { model.buyWithCoins(booster) } label: {
                    HStack(spacing: 6) {
                        Image("coin").resizable().scaledToFit().frame(width: 26, height: 26)
                        Text("\(model.price(booster))").font(font(22)).foregroundStyle(Color.white)
                    }
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(Capsule().fill(LinearGradient(colors: [PlayUI.hex("#ffdf5a"), PlayUI.hex("#f79b0c")],
                                                              startPoint: .top, endPoint: .bottom)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("button.coins")
            }
            Button { model.closeCard() } label: {
                Text(PlayText.t("common.close")).font(font(17)).foregroundStyle(PlayUI.ink.opacity(0.6))
                    .frame(minWidth: 88, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("button.close")
        }
    }

    private func pill(_ text: String, colors: [Color], play: Bool = false) -> some View {
        HStack(spacing: 8) {
            if play {
                PlayTriangle().fill(Color.white).frame(width: 16, height: 18)
            }
            Text(text).font(font(22)).foregroundStyle(Color.white)
        }
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(Capsule().fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)))
    }

    private var header: String {
        switch card {
        case .twist: return PlayText.t("twist.title")
        case .newBooster: return PlayText.t("boost.new")
        case .offer(let booster): return PlayText.t("boost." + booster.rawValue)
        }
    }

    private var headerColors: [Color] {
        switch card {
        case .twist, .newBooster: return [PlayUI.hex("#b98cff"), PlayUI.hex("#6b35d8")]
        case .offer: return [PlayUI.hex("#62c4ff"), PlayUI.hex("#1c74dd")]
        }
    }

    private var name: String {
        switch card {
        case .twist(let kind): return PlayText.t("twist." + kind)
        case .newBooster(let booster): return PlayText.t("boost." + booster.rawValue)
        case .offer: return ""
        }
    }

    private var detail: String {
        switch card {
        case .twist(let kind): return PlayText.t("twist." + kind + ".d")
        case .newBooster(let booster):
            return PlayText.t("boost." + booster.rawValue + ".d") + "\n" + PlayText.t("boost.gift", n: 2)
        case .offer(let booster): return PlayText.t("boost." + booster.rawValue + ".d")
        }
    }

    private var imageName: String {
        switch card {
        case .twist(let kind):
            switch kind {
            case "gold": return "candy_gold"
            case "ice": return "candy_sky"
            case "mystery": return "sack"
            case "pair": return "frog_pink_idle"
            case "sleepy": return "gus_sleep"
            case "snail": return "snail"
            case "key": return "lock"
            default: return "gus_idle"
            }
        case .newBooster(let booster), .offer(let booster):
            return booster.imageName
        }
    }
}

/// The play triangle of rewarded buttons.
struct PlayTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
