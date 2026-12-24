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
    /// Pads in play at the end. The rescue adds one and 7 is the most (R01 B-003).
    var padCount: Int = 5
    /// Candy Rain: pictures seen.
    var waves: Int = 1

    var goldCandies: Int { return stats.gold }

    @MainActor static var last: PlayOutcome?
}

/// Cards the board shows over the field. The scene is paused while one is open.
enum PlayCard: Equatable {
    case twist(String)
    case newBooster(FrogBooster)
    case offer(FrogBooster)
}

/// The parts of the board that change with every candy. They have their own small views (`PlayTitle`), because a change
/// in FrogBoardModel builds the whole board anew, and that many times a second made the frogs stutter.
@MainActor
final class PlayMeter: ObservableObject {
    @Published private(set) var progress = 0.0
    @Published var title = ""
    /// Candy Rain: "Wave 3", in yellow next to the score (R02-07).
    @Published var waveText: String?

    /// Steps smaller than a point of the bar are left out.
    func show(_ share: Double) {
        if abs(share - progress) >= 0.005 || (share >= 1 && progress < 1) || (share <= 0 && progress > 0) { progress = share }
    }
}

/// Lines and pads for VoiceOver and the UI tests: where they are and what they say.
@MainActor
final class PlayLabels: ObservableObject {
    struct Item: Equatable {
        let frame: CGRect
        let text: String
    }
    @Published private(set) var lanes: [Item] = []
    @Published private(set) var pads: [Item] = []

    func read(_ scene: FrogScene) {
        let newLanes = scene.laneFrames().enumerated().map { Item(frame: $0.element, text: scene.laneDescription($0.offset)) }
        let newPads = scene.padFrames().enumerated().map { Item(frame: $0.element, text: scene.padDescription($0.offset)) }
        if newLanes != lanes { lanes = newLanes }
        if newPads != pads { pads = newPads }
    }
}

/// Connects the scene with sound, vibration, boosters, the save file and PlaySession.
@MainActor
final class FrogBoardModel: ObservableObject, FrogSceneHost {
    let scene: FrogScene
    let meter = PlayMeter()
    let labels = PlayLabels()
    @Published var toast: String?
    @Published var card: PlayCard?
    @Published var isSelecting = false
    /// Hard or Super hard: the coloured tag next to the title.
    @Published private(set) var hardTag: (text: String, isSuper: Bool)?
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
    private var rain: CandyRainModel?
    @Published private(set) var isWatchingAd = false
    /// The Daily Picture is still being made.
    @Published private(set) var isLoading = false
    private var isWaitingForGap = false
    /// Progress when the level began. The booster bar must not change while the level ends.
    private var startProgress = 0

    /// Coins on their way from a gold candy to the coin counter (R01 B-051).
    struct FlyingCoin: Identifiable {
        let id: Int
        let from: CGPoint
    }
    @Published private(set) var flyingCoins: [FlyingCoin] = []
    /// Shown on top of the wallet until the level is won. The coins are paid at the end, as before.
    @Published private(set) var coinBonus = 0
    private var coinNumber = 0
    private var isPaid = false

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

    var isNoIntro: Bool { return LFLaunch.current.noIntro }

    func start(services: GameServices, levels: [FrogLevel], pictures: [Picture], daily: GeneratedLevel?) {
        guard self.services == nil else { return }
        self.services = services
        sound = PlaySoundPlayer(audio: services.audio)
        haptics = PlayHaptics(haptics: services.haptics)
        scene.numberFontName = FontRegistry.postScriptName(file: "baloo-2-800")
        startProgress = services.save.data.highestLevelFinished + 1
        scene.pointsPerCandy = services.config.values.game.rainPointsPerCandy
        applyPrefs()
        defer { scene.ambientWorld = world }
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
            meter.title = PlayText.t("common.level", n: number)
            if let tag = level.hard {
                hardTag = (PlayText.t(tag == .superHard ? "play.super" : "play.hard"), tag == .superHard)
            }
            scene.load(level.definition, mode: .journey)
            showIntroCards(level)
            updateGuide()
        case .daily:
            meter.title = PlayText.t("play.daily")
            let day = Int(session.seed)
            // The player's own world, as in the prototype (R01 B-036).
            let next = min(levels.count, startProgress) - 1
            if levels.indices.contains(next) { world = max(1, min(6, levels[next].world)) }
            // Ready since Home, nearly always (R01 B-053).
            if let daily = daily {
                scene.load(daily.definition, mode: .daily)
                return
            }
            isLoading = true
            Task {
                let made = await Task.detached(priority: .userInitiated) {
                    PictureGenerator.daily(pictures, day: day)
                }.value
                isLoading = false
                scene.load(made.definition, mode: .daily)
            }
        case .endless:
            let seed = Int(session.seed % 99_991)
            let run = CandyRainModel(pictures: pictures, seed: seed, rules: services.config.values.game)
            rain = run
            world = 1 + seed % 6
            updateRainTitle()
            scene.load(run.definition, mode: .endless)
            run.prepareNext()
        }
    }

    // MARK: Candy Rain

    /// "1 240 · Wave 3" in the HUD.
    private func updateRainTitle() {
        let wave = PlayText.t("play.wave", n: (rain?.wave ?? 0) + 1)
        meter.title = LFText.number(scene.stats.score)
        if meter.waveText != wave { meter.waveText = wave }
    }

    func sceneNeedsWave() {
        guard let rain = rain else { return }
        let next = rain.addWave(scene.state, to: scene.definition)
        scene.appendWave(next.0, next.1, text: PlayText.t("play.wave", n: rain.wave + 1))
        updateRainTitle()
        rain.prepareNext()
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
            track("twist_seen", ["kind": intro])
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
        let hat = LFPrefs.hat(save, isPass: services?.store.isPass ?? false)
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
        guard session.mode == .journey else { return false }
        return startProgress < opensAt(booster) && session.level < opensAt(booster)
    }

    var showsBoosters: Bool {
        return session.mode != .journey || session.level >= opensAt(.hint) || startProgress >= opensAt(.hint)
    }

    func count(_ booster: FrogBooster) -> Int {
        guard let services = services else { return 0 }
        var n = services.economy.count(of: booster.rawValue)
        if booster == .hint { n += services.economy.freeHintsLeft(isPass: services.store.isPass) }
        return n
    }

    func use(_ booster: FrogBooster) {
        guard let services = services, !scene.isOver, !isLoading else { return }
        services.audio.play(.button, volume: 0.55)
        haptics.fire(.light)
        if isLocked(booster) {
            show("common.locked", n: opensAt(booster))
            return
        }
        if count(booster) <= 0 {
            card = .offer(booster)
            return
        }
        // Hint and Shuffle need tongues at home. Wait for the next gap instead of doing nothing (R01 B-055).
        if booster == .hint || booster == .shuffle, scene.hasLicksInFlight {
            guard !isWaitingForGap else { return }
            isWaitingForGap = true
            Task {
                for _ in 0..<120 where scene.hasLicksInFlight { try? await Task.sleep(nanoseconds: 8_000_000) }
                isWaitingForGap = false
                if !scene.hasLicksInFlight { start(booster) } else { show("play.wait") }
            }
            return
        }
        start(booster)
    }

    private func start(_ booster: FrogBooster) {
        guard let services = services, !scene.isOver else { return }
        switch booster {
        case .hint:
            guard !scene.hasLicksInFlight, !isBusyWithSolver, let snap = scene.snapshot() else { return }
            isBusyWithSolver = true
            Task {
                let path = await Task.detached(priority: .userInitiated) {
                    FrogEngine.solve(snap.definition, snap.state, maxNodes: 12_000)
                }.value
                isBusyWithSolver = false
                // Empty path: the frogs on the pads finish it alone, no tap is needed (R01 B-055).
                if let path = path, path.isEmpty { return }
                guard let line = path?.first else {
                    show("play.nohint")   // costs nothing when there is no way through
                    track("hint_no_solution", ["level": String(session.level)])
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

    /// "Free" on the offer card: a rewarded ad for one piece. Always answers (R01 B-007).
    func buyWithAd(_ booster: FrogBooster) {
        guard let services = services, !isWatchingAd else { return }
        isWatchingAd = true
        Task {
            let result = RewardResult(await services.watchRewarded(booster == .hint ? .hint : .booster))
            isWatchingAd = false
            if result == .earned {
                services.economy.addBooster(booster.rawValue, count: 1)
                track("booster_bought", ["kind": booster.rawValue, "way": "ad"])
                card = nil
            } else if let key = result.messageKey {
                showText(L(key))
            }
        }
    }

    func buyWithCoins(_ booster: FrogBooster) {
        guard let services = services, card == .offer(booster), !isWatchingAd else { return }
        if services.economy.spendCoins(price(booster), item: booster.rawValue) {
            services.economy.addBooster(booster.rawValue, count: 1)
            track("booster_bought", ["kind": booster.rawValue, "way": "coins"])
            services.audio.play(.coin, volume: 0.7)
            card = nil
            objectWillChange.send()
        } else {
            show("common.nocoins")
        }
    }

    private func track(_ name: String, _ params: [String: String]) {
        services?.analytics.log(.custom(name: name, params: params))
    }

    private func show(_ key: String, n: Int? = nil) {
        showText(n.map { PlayText.t(key, n: $0) } ?? PlayText.t(key))
    }

    private func showText(_ text: String) {
        if toast != text { toast = text }   // tapping on full pads must not build the board anew each time
        UIAccessibility.post(notification: .announcement, argument: text)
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

    #if DEBUG
    func scenePlay(_ sound: PlaySound, volume: Float) { FrameProbe.part("sound") { self.sound?.play(sound, volume: volume) } }
    func sceneHaptic(_ kind: PlayHaptic) { FrameProbe.part("haptic") { haptics.fire(kind) } }
    #else
    func scenePlay(_ sound: PlaySound, volume: Float) { self.sound?.play(sound, volume: volume) }
    func sceneHaptic(_ kind: PlayHaptic) { haptics.fire(kind) }
    #endif
    func sceneToast(_ key: String, n: Int?) { show(key, n: n) }

    func sceneDidMove(line: Int) {
        session.reportMove()
        refreshFrames()
        updateGuide()
    }

    /// Tutorial arrow (coach() in app.js): levels 1 and 2 follow the stored solution for the first taps,
    /// level 3 points once at a frog whose colour is not in the bottom row.
    private func updateGuide() {
        // Not again when a finished tutorial level is replayed (R01 B-022).
        guard session.mode == .journey, let level = level, level.id <= 3,
              let save = services?.save, !LFPrefs.read(save).coachDone.contains(level.id) else {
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

    func sceneProgress(_ share: Double) {
        meter.show(share)
        if rain != nil { updateRainTitle() }
    }

    func sceneGoldEaten(at point: CGPoint) {
        guard session.mode != .endless else { return }   // Candy Rain pays by score
        coinNumber += 1
        flyingCoins.append(FlyingCoin(id: coinNumber, from: CGPoint(x: fieldFrame.minX + point.x, y: fieldFrame.minY + point.y)))
    }

    func coinLanded(_ id: Int) {
        flyingCoins.removeAll { $0.id == id }
        sound?.play(.coin)
        if !isPaid { coinBonus += services?.config.values.game.goldCandyCoins ?? 5 }
    }

    func sceneFrogAte(color: Int, count: Int, freePads: Int) {
        refreshFrames()   // the pads say how much is left
        guard UIAccessibility.isVoiceOverRunning else { return }
        let text = PlayText.t("a11y.ate", ["c": PlayText.colorName(color).capitalized, "n": "\(count)", "f": "\(freePads)"])
        UIAccessibility.post(notification: .announcement, argument: text)
    }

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
        labels.read(scene)
    }

    func sceneDidWin(_ stats: PlayStats) {
        // MoneyFlow pays the gold candies now, so they must not be counted twice in the bar.
        isPaid = true
        coinBonus = 0
        let stars = stats.revives > 0 ? 1 : (stats.boosters > 0 ? 2 : 3)
        // Gold coins are paid by MoneyFlow.levelEnded(.journeyWon(goldCandies:)); screens read PlayOutcome.last.
        PlayOutcome.last = PlayOutcome(level: session.level, mode: session.mode, stars: stars, stats: stats)
        session.reportWin(stars: stars, score: stats.score)
    }

    func sceneDidFail(_ stats: PlayStats, share: Double, left: Int) {
        sound?.play(.fail)   // here, so that it lowers the music (R01 B-050)
        PlayOutcome.last = PlayOutcome(level: session.level, mode: session.mode, stars: 0, stats: stats,
                                       share: share, candiesLeft: left, padCount: scene.state.padCount,
                                       waves: rain?.waveCount ?? 1)
        session.reportFail(score: stats.score)
    }
}

// MARK: - View

/// The play screen below the shell's banner: HUD, the SpriteKit field, the booster bar and the in-play cards.
struct FrogBoard: View {
    @EnvironmentObject private var services: GameServices
    @EnvironmentObject private var save: SaveStore
    @EnvironmentObject private var app: LFApp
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
    @State private var coinTarget = CGPoint.zero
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
                // The pond goes on under the banner strip and the home indicator (R01 B-026).
                let own = proxy.frame(in: .named(FrogBoard.space))
                let frame = CGRect(x: own.minX, y: own.minY, width: own.width,
                                   height: max(own.height, UIScreen.main.bounds.height))
                Image(model.backdropName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: frame.width, height: frame.height)
                    .clipped()
                    .onAppear { model.backdropFrame = frame }
                    .onChange(of: frame) { _, frame in model.backdropFrame = frame }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        )
        .overlay(alignment: .topLeading) {
            ZStack {
                ForEach(model.flyingCoins) { coin in
                    FlyingCoinView(from: coin.from, to: coinTarget) { model.coinLanded(coin.id) }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .overlay { cardOverlay }
        .coordinateSpace(.named(FrogBoard.space))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("play.board")
        .onAppear {
            let daily = app.money.daily
            model.start(services: services, levels: levels, pictures: pictures,
                        daily: session.mode == .daily && daily.day == Int(session.seed) ? daily.level : nil)
        }
        .onChange(of: session.revives) { _, _ in model.rescue() }
        .onChange(of: model.card != nil, initial: true) { _, isOpen in app.setBoardCard(open: isOpen, of: session) }
        .onDisappear { app.setBoardCard(open: false, of: session) }
        .onChange(of: isPaused) { _, paused in if !paused { model.applyPrefs() } }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.reduceMotionStatusDidChangeNotification)) { _ in
            model.applyPrefs()
        }
    }

    // MARK: HUD

    private var hud: some View {
        HStack(spacing: 10) {
            if let onPause = onPause {
                // The same button as the gear on Home, with its dark edge.
                LFRoundButton(glyph: .pause, label: PlayText.t("pause.title"), id: "button.pause") {
                    services.audio.play(.button, volume: 0.55)
                    onPause()
                }
            }
            VStack(spacing: 4) {
                HStack(spacing: 7) {
                    PlayTitle(meter: model.meter, fontName: FrogBoard.fontName)
                    if let tag = model.hardTag {
                        Text(tag.text)
                            .font(font(13))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(PlayUI.hex(tag.isSuper ? "#D42452" : "#A81FB8")))
                            .overlay(Capsule().strokeBorder(Color.white, lineWidth: 2))
                    }
                }
                PlayProgress(meter: model.meter)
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
                    .background(GeometryReader { proxy in
                        let frame = proxy.frame(in: .named(FrogBoard.space))
                        Color.clear
                            .onAppear { coinTarget = CGPoint(x: frame.midX, y: frame.midY) }
                            .onChange(of: frame) { _, frame in coinTarget = CGPoint(x: frame.midX, y: frame.midY) }
                    })
                Text(LFText.number(save.data.coins + model.coinBonus))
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
            PlayTargets(labels: model.labels, model: model)
            if model.isLoading {
                Text(PlayText.t("splash.loading"))
                    .font(font(19))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(PlayUI.hud))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("play.loading")
            }
            if let toast = model.toast, model.card == nil {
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
        .opacity(model.showsBoosters ? (model.isLoading ? 0.45 : 1) : 0)
        .allowsHitTesting(model.showsBoosters && !model.isLoading)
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
                // Down to the bottom of the phone. The banner is hidden meanwhile (LFPlayView).
                LF.scrim.padding(.bottom, -400).ignoresSafeArea()
                PlayCardView(card: card, model: model)
                    .modifier(LFPopIn(sound: cardSound(card)))
                if let toast = model.toast {
                    LFToast(text: toast)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 24)
                        .allowsHitTesting(false)
                }
            }
            .transition(.opacity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(cardID(card))
        }
    }

    private func cardSound(_ card: PlayCard) -> SoundName {
        if case .offer = card { return .popup }
        return .unlock
    }

    private func cardID(_ card: PlayCard) -> String {
        switch card {
        case .twist: return "screen.twist"
        case .newBooster: return "screen.unlock"
        case .offer: return "screen.booster"
        }
    }
}

private struct PlayTitle: View {
    @ObservedObject var meter: PlayMeter
    let fontName: String

    var body: some View {
        Text(meter.title)
            .font(.custom(fontName, fixedSize: 19))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        if let wave = meter.waveText {
            Text(wave)
                .font(.custom(fontName, fixedSize: 17))
                .foregroundStyle(PlayUI.hex("#FFD84A"))
                .lineLimit(1)
                .fixedSize()
        }
    }
}

private struct PlayProgress: View {
    @ObservedObject var meter: PlayMeter

    var body: some View {
        GeometryReader { bar in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.35))
                Capsule()
                    .fill(LinearGradient(colors: [PlayUI.hex("#ffd84a"), PlayUI.hex("#f7a50c")], startPoint: .top, endPoint: .bottom))
                    .frame(width: meter.progress <= 0 ? 0 : max(10, bar.size.width * CGFloat(min(1, meter.progress))))
            }
        }
    }
}

/// One element per line and per pad for VoiceOver and the UI tests. Touches go through to the scene, which acts on touch down.
private struct PlayTargets: View {
    @ObservedObject var labels: PlayLabels
    let model: FrogBoardModel

    var body: some View {
        ForEach(Array(labels.lanes.enumerated()), id: \.offset) { index, item in
            target(item)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("lane.\(index)")
                .accessibilityAction { _ = model.scene.tapLine(index) }
        }
        ForEach(Array(labels.pads.enumerated()), id: \.offset) { index, item in
            target(item)
                .accessibilityIdentifier("pad.\(index)")
                .accessibilityAction { if model.isSelecting { model.scene.chooseBigLick(pad: index) } }
        }
    }

    private func target(_ item: PlayLabels.Item) -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.001))
            .frame(width: item.frame.width, height: item.frame.height)
            .position(x: item.frame.midX, y: item.frame.midY)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(item.text)
    }
}

/// A coin that flies to the counter in 620 ms and lands with a sound.
private struct FlyingCoinView: View {
    static let seconds = 0.62
    let from: CGPoint
    let to: CGPoint
    let landed: () -> Void
    @State private var isThere = false

    var body: some View {
        Image("coin")
            .resizable()
            .scaledToFit()
            .frame(width: 30, height: 30)
            .position(isThere ? to : from)
            .onAppear {
                withAnimation(.easeIn(duration: FlyingCoinView.seconds)) { isThere = true }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(FlyingCoinView.seconds * 1_000_000_000))
                    landed()
                }
            }
    }
}

enum PlayUI {
    static let hud = Color(red: 10 / 255, green: 28 / 255, blue: 62 / 255).opacity(0.72)
    static let card = hex("#fffaf0")
    static let ink = hex("#2d1f45")

    static func hex(_ text: String) -> Color { return Color(uiColor: PlayColor.hex(text)) }
}

/// The small cards of the play screen: twist, new booster and booster offer. Same parts as every other card (R01 B-029).
struct PlayCardView: View {
    let card: PlayCard
    @ObservedObject var model: FrogBoardModel

    var body: some View {
        LFCard(title: header, tone: tone) {
            Image(imageName)
                .resizable()
                .scaledToFit()
                .frame(height: 128)
                .padding(.top, -2)
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            if !name.isEmpty {
                Text(name).font(LF.body(24, 800)).padding(.bottom, 2)
            }
            Text(detail)
                .font(LF.body(18, 600))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)
            buttons
        }
        .disabled(model.isWatchingAd)
    }

    @ViewBuilder
    private var buttons: some View {
        switch card {
        case .twist, .newBooster:
            Button(PlayText.t("common.gotit")) { model.closeCard() }
                .lfButton(.green, .normal, wide: true)
                .accessibilityIdentifier("button.gotit")
        case .offer(let booster):
            HStack(spacing: 12) {
                Button { model.buyWithAd(booster) } label: { LFLabel(text: PlayText.t("common.free"), lead: .play) }
                    .lfButton(.pink, .normal, wide: true)
                    .accessibilityIdentifier("button.free")
                Button { model.buyWithCoins(booster) } label: {
                    LFLabel(text: LFText.number(model.price(booster)), lead: .image("coin"))
                }
                .lfButton(.yellow, .normal, wide: true)
                .accessibilityIdentifier("button.coins")
            }
            Button(PlayText.t("common.close")) { model.closeCard() }
                .lfButton(.grey, .small, wide: true)
                .padding(.top, 8)
                .accessibilityIdentifier("button.close")
        }
    }

    private var header: String {
        switch card {
        case .twist: return PlayText.t("twist.title")
        case .newBooster: return PlayText.t("boost.new")
        case .offer(let booster): return PlayText.t("boost." + booster.rawValue)
        }
    }

    private var tone: LFTone {
        switch card {
        case .twist, .newBooster: return .purple
        case .offer: return .blue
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
            case "ice": return "twist_ice"
            case "mystery": return "sack"
            case "pair": return "twist_pair"
            case "sleepy": return "gus_sleep"
            case "snail": return "snail"
            case "key": return "candy_key"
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
