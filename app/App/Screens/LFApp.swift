import Combine
import SwiftUI

enum LFTab: String, CaseIterable, Identifiable {
    case shop, gallery, home, map, hats

    var id: String { return rawValue }

    var title: String {
        return L(self == .home ? "nav.play" : "nav.\(rawValue)")
    }

    var icon: String {
        switch self {
        case .shop: return "shop"
        case .gallery: return "gallery"
        case .home: return "gus_idle"
        case .map: return "pad"
        case .hats: return "hat_party"
        }
    }

    /// The accessibility id the UI tests use: tab.shop, tab.gallery, tab.pond, tab.map, tab.hats.
    var testID: String {
        return "tab." + (self == .home ? "pond" : rawValue)
    }
}

/// Cards over the tab screens.
enum LFSheet: Equatable {
    case settings
    case daily
    case rain
    case gift(LFGift)
    case picture(Int)
    /// All levels are won.
    case finale
}

/// A gift popup. Both kinds are already paid by MoneyFlow; the card only shows them (and can double a level gift).
enum LFGift: Equatable {
    case level(GiftInput)
    case pass(PassGift)
}

/// What a play screen shows first when a launch argument asks for it.
enum LFStartCard: Equatable {
    case none, welcome, pause, win, rescue, lost, rainOver, twist(String), unlock(String), booster(String), reminder
}

/// One level being played: the session plus what the shell needs to know about it.
@MainActor
final class LFRun: Identifiable {
    let session: PlaySession
    let level: FrogLevel?
    var startCard: LFStartCard
    let id = UUID()

    init(session: PlaySession, level: FrogLevel?, startCard: LFStartCard = .none) {
        self.session = session
        self.level = level
        self.startCard = startCard
    }
}

/// Navigation for the whole app. Screens own navigation; this is the one place that changes it.
@MainActor
final class LFApp: ObservableObject {
    enum Route {
        case splash
        case tabs
        case play(LFRun)
    }

    @Published var route: Route = .splash
    @Published var tab: LFTab = .home
    @Published var sheet: LFSheet?
    @Published var paywallPlan: String?
    @Published var showsAdPlaceholder = false
    @Published var toast: String?
    /// A card of the play field is open: the shell hides the banner.
    @Published private(set) var isBoardCardOpen = false
    private var cardOwner: ObjectIdentifier?

    /// The old board may disappear after the new one has opened its card: it must not clear that (R02-08).
    func setBoardCard(open: Bool, of session: PlaySession) {
        let id = ObjectIdentifier(session)
        if open {
            cardOwner = id
        } else {
            guard cardOwner == nil || cardOwner == id else { return }
            cardOwner = nil
        }
        if isBoardCardOpen != open { isBoardCardOpen = open }
    }

    let services: GameServices
    let money: MoneyFlow
    let levels: [FrogLevel]
    let pictures: [Picture]
    let launch: LFLaunch
    /// Builds the play field: session, paused, pause button action.
    let board: (PlaySession, Bool, @escaping () -> Void) -> AnyView
    let thumbnails = LFThumbnails()

    /// Tries of each level since the app started, for level_start.
    private(set) var tries: [Int: Int] = [:]
    private var toastTask: Task<Void, Never>?

    init(services: GameServices, money: MoneyFlow, levels: [FrogLevel], pictures: [Picture], launch: LFLaunch = .current,
         board: @escaping (PlaySession, Bool, @escaping () -> Void) -> AnyView) {
        self.services = services
        self.money = money
        self.levels = levels
        self.pictures = pictures
        self.launch = launch
        self.board = board
        services.notifications.title = L("rem.note.title")
        services.notifications.body = L("rem.note.body")
        if launch.isPreview { applyPreviewSave() }
    }

    // MARK: Facts

    var levelCount: Int { return max(1, levels.count) }

    /// The next level to play.
    var currentLevel: Int {
        return min(levelCount, services.save.data.highestLevelFinished + 1)
    }

    func level(_ number: Int) -> FrogLevel? {
        return levels.indices.contains(number - 1) ? levels[number - 1] : nil
    }

    var currentWorld: Int {
        return level(currentLevel)?.world ?? 1
    }

    var rules: FrogRules { return services.config.values.game }

    var isTutorialDue: Bool {
        let data = services.save.data
        return !data.tutorialDone && data.highestLevelFinished == 0
    }

    /// The phone's Reduce Motion or the game's own switch: no turning, bobbing or popping (R01 B-040).
    var isCalm: Bool {
        return UIAccessibility.isReduceMotionEnabled || LFPrefs.read(services.save).calmMotion
    }

    var isEverythingEaten: Bool { return !levels.isEmpty && services.save.data.highestLevelFinished >= levelCount }

    /// Once, on Home, when no other card is open (R01 B-038).
    func showFinaleIfDue() {
        guard isEverythingEaten, sheet == nil, !LFPrefs.read(services.save).finaleShown else { return }
        LFPrefs.change(services.save) { $0.finaleShown = true }
        sheet = .finale
    }

    // MARK: Moves

    func splashFinished() {
        if isTutorialDue {
            play(level: 1, startCard: .welcome)
        } else {
            route = .tabs
            tab = .home
        }
    }

    /// Game events of GAME-DESIGN 12 that the kit does not have.
    func track(_ name: String, _ params: [String: String] = [:]) {
        services.analytics.log(.custom(name: name, params: params))
    }

    func open(_ tab: LFTab) {
        if tab == .gallery { track("gallery_open") }
        sheet = nil
        self.tab = tab
        route = .tabs
    }

    func goHome() {
        clearTryHat()
        sheet = nil
        tab = .home
        route = .tabs
    }

    func goMap() {
        clearTryHat()
        sheet = nil
        tab = .map
        route = .tabs
    }

    func play(level requested: Int, startCard: LFStartCard = .none) {
        let number = max(1, min(levelCount, requested))
        sheet = nil
        tries[number, default: 0] += 1
        let session = money.journeySession(level: number)
        route = .play(LFRun(session: session, level: level(number), startCard: startCard))
    }

    func playNext() {
        play(level: currentLevel)
    }

    func playDaily(startCard: LFStartCard = .none) {
        sheet = nil
        let session = money.dailySession() ?? PlaySession(mode: .daily, level: 0, seed: UInt32(truncatingIfNeeded: PictureGenerator.dayNumber()))
        route = .play(LFRun(session: session, level: nil, startCard: startCard))
        track("daily_start")
    }

    func playRain(startCard: LFStartCard = .none) {
        sheet = nil
        let session = PlaySession(mode: .endless, level: 0, seed: UInt32.random(in: 1...UInt32.max))
        route = .play(LFRun(session: session, level: nil, startCard: startCard))
    }

    func replay(_ run: LFRun) {
        switch run.session.mode {
        case .journey: play(level: run.session.level)
        case .daily: playDaily()
        case .endless: playRain()
        }
    }

    func openPaywall(from source: PaywallSource, plan: String = "year") {
        paywallPlan = plan
        money.openPaywall(from: source)
    }

    func closePaywall() {
        money.paywallClosed()
    }

    func say(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_900_000_000)
            if Task.isCancelled { return }
            self?.toast = nil
        }
    }

    func tapFeedback() {
        services.audio.play(.button)
        services.haptics.tap()
    }

    func clearTryHat() {
        if !LFPrefs.read(services.save).tryHat.isEmpty {
            LFPrefs.change(services.save) { $0.tryHat = "" }
        }
    }

    // MARK: Launch arguments

    /// Only with -preview, whose save file is thrown away: the arguments may set up any progress.
    private func applyPreviewSave() {
        let save = services.save
        let wanted = launch.level
        let screen = launch.screen ?? ""
        var finishedLessons: [Int] = []
        defer { LFPrefs.change(save) { $0.coachDone = finishedLessons } }
        save.update { data in
            if let coins = launch.coins { data.coins = coins } else if !screen.isEmpty { data.coins = 2480 }
            if !screen.isEmpty, !["splash", "onboarding", "tutorial1", "tutorial2", "tutorial3"].contains(screen) {
                data.tutorialDone = true
            }
            if let level = wanted, level > 1 {
                data.highestLevelFinished = level - 1
                data.tutorialDone = true
                for done in 1..<level {
                    data.stars[done] = done % 7 == 3 ? 2 : 3
                }
            } else if !screen.isEmpty, !screen.hasPrefix("tutorial"), screen != "onboarding", screen != "splash", launch.level == nil {
                // A believable middle of the game for screenshots: level 28 is next.
                data.highestLevelFinished = 27
                for done in 1...27 { data.stars[done] = done % 7 == 3 ? 2 : 3 }
            }
            for done in 1...3 where data.highestLevelFinished >= done { finishedLessons.append(done) }
            if screen == "daily" {
                // A live 4-day streak: yesterday was solved.
                data.dailyStreak = 4
                data.dailyDoneKeys = [DayClock.yesterdayKey(before: Date())]
            }
            if screen == "rain" || screen == "rainover" {
                data.bestScores[CandyRainModel.modeKey] = 4830
            }
        }
    }

    /// Where the app starts with -screen. Returns false when the normal splash should run.
    func routeForLaunch() -> Bool {
        guard launch.isPreview || launch.screen != nil, let screen = launch.screen else { return false }
        let level = launch.level
        switch screen {
        case "splash":
            route = .splash
            return true
        case "onboarding":
            if let step = launch.step {
                play(level: max(1, min(3, step)), startCard: .none)
            } else {
                play(level: 1, startCard: .welcome)
            }
        case "tutorial1", "tutorial2", "tutorial3":
            play(level: Int(String(screen.last ?? "1")) ?? 1)
        case "home", "pond":
            open(.home)
        case "map":
            open(.map)
        case "gallery":
            open(.gallery)
        case "hats":
            open(.hats)
        case "shop":
            open(.shop)
        case "settings":
            open(.home); sheet = .settings
        case "daily":
            open(.home); sheet = .daily
        case "rain":
            open(.home); sheet = .rain
        case "gift":
            open(.home)
            sheet = .gift(.level(GiftInput(coins: rules.giftCoins, boosters: [.pad: 1, .hint: 1], source: .level(30))))
        case "paywall":
            open(.shop)
            openPaywall(from: .shop, plan: launch.plan == "month" ? "month" : "year")
        case "play":
            let kind = launch.mode ?? launch.kind
            if kind == "rain" { playRain() } else if kind == "daily" { playDaily() } else {
                startPlay(level ?? currentLevel, card: .none)
            }
        case "rainplay":
            playRain()
        case "rainover":
            playRain(startCard: .rainOver)
        case "pause":
            startPlay(level ?? currentLevel, card: .pause)
        case "win":
            startPlay(level ?? 27, card: .win)
        case "rescue", "fail":
            startPlay(level ?? currentLevel, card: .rescue)
        case "lost":
            startPlay(level ?? currentLevel, card: .lost)
        case "twist":
            let kind = launch.kind ?? "ice"
            let at = levels.first { $0.intro == kind }?.id ?? 21
            // The play field shows the twist card itself (level.intro, once).
            startPlay(level ?? at, card: .none)
        case "unlock":
            let kind = launch.kind ?? "shuffle"
            startPlay(level ?? (FrogBooster(rawValue: kind)?.opensAtLevel ?? 12), card: .unlock(kind))
        case "booster":
            startPlay(level ?? max(17, currentLevel), card: .booster(launch.kind ?? "lick"))
        case "ad":
            open(.home)
            showsAdPlaceholder = true
        default:
            return false
        }
        return true
    }

    private func startPlay(_ number: Int, card: LFStartCard) {
        play(level: number, startCard: card)
        if case .play(let run) = route { run.startCard = card }
    }
}
