import StoreKit
import SwiftUI

/// Moves counted by the shell for Gus' coach bubble (levels 1-3).
@MainActor
final class LFPlayHUD: ObservableObject {
    @Published var moves: Int = 0
}

/// What the result cards show. Built from MoneyFlow's ResultScreenInput (coins are already paid).
private struct LFEnd: Equatable {
    var didWin: Bool
    var stars: Int
    var coins: Int
    var score: Int
    var isNewBest = false
    var best = 0
    var canDouble = false
}

private enum LFOverlay: Equatable {
    case none, welcome, paused, rescue, lost, win(LFEnd), rainOver(LFEnd), reminder(LFEnd)
    case unlock(String), booster(String)
}

/// Screens 02-05, 08-15, 18, 19 (and 26/27 by launch argument): the shell around the play field.
/// The field (FrogBoard, play agent) owns HUD, background, booster bar, twist / new-booster-in-play / offer cards.
/// The shell owns the banner under it, the coach bubble, the welcome, pause, rescue, lost, win, rain-over and
/// reminder cards, and the end-of-level order through MoneyFlow (docs/MONEY-API.md).
struct LFPlayView: View {
    @EnvironmentObject private var app: LFApp
    @EnvironmentObject private var services: GameServices
    @EnvironmentObject private var money: MoneyFlow
    @EnvironmentObject private var director: AdDirector
    @EnvironmentObject private var save: SaveStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview

    let run: LFRun
    @ObservedObject private var session: PlaySession
    @StateObject private var hud = LFPlayHUD()
    @State private var overlay: LFOverlay = .none
    @State private var bannerHeight: CGFloat?
    @State private var isBusy = false
    @State private var didDouble = false
    @State private var shownCoins = 0
    @State private var dailyGrid: [String]?
    @State private var dailyTitle: String?
    @State private var result: ResultScreenInput?
    @State private var rescueOffer: RescueOffer?
    @State private var started = false
    /// True for a moment after a card came up by itself.
    @State private var ignoresTaps = false
    /// A plain curtain between the finished board and an ad (R02-03).
    @State private var showsCurtain = false
    @State private var isLeaving = false
    /// Where the player goes when the pass screen after the third ad is closed (R02-02).
    @State private var afterPaywall: (() -> Void)?

    init(run: LFRun) {
        self.run = run
        _session = ObservedObject(wrappedValue: run.session)
    }

    private var level: FrogLevel? { return run.level }
    private var mode: GameMode { return session.mode }

    private var isBoardPaused: Bool {
        return overlay != .none || director.isShowingAd || scenePhase != .active || money.paywallRequest != nil
    }

    private var isBannerHidden: Bool {
        return overlay != .none || app.isBoardCardOpen || money.paywallRequest != nil
    }

    var body: some View {
        GeometryReader { geometry in
            let reserved = bannerHeight ?? money.reservedBannerHeight(width: geometry.size.width)
            ZStack {
                VStack(spacing: 0) {
                    ZStack(alignment: .bottom) {
                        app.board(session, isBoardPaused, { pause() })
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if let coach = coachText {
                            LFCoachBubble(text: coach.0, pose: coach.1)
                                .padding(.horizontal, 12)
                                .padding(.bottom, 6)
                                // Into the empty banner strip: levels 1-3 have no banner, and the frogs stay visible.
                                .offset(y: reserved * 0.6)
                                .allowsHitTesting(false)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    money.bannerView(level: session.journeyLevel, width: geometry.size.width, height: reserved)
                        .frame(width: geometry.size.width, height: reserved)
                        // R01-04: no live ad next to an open card.
                        .opacity(isBannerHidden ? 0 : 1)
                        .allowsHitTesting(!isBannerHidden)
                }
                // Over the board, under the cards: the result fades in on the curtain, then the curtain goes (R02-03).
                // Always in place: an inserted view fades in, and that fade then plays while the ad goes away.
                LF.pondBlue
                    .ignoresSafeArea()
                    .opacity(showsCurtain ? 1 : 0)
                    .animation(showsCurtain ? nil : .easeOut(duration: 0.25), value: showsCurtain)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .zIndex(4)
                if overlay != .none {
                    overlayView
                        .zIndex(5)
                }
                // A tap meant for a frog must not press "Free" on a card that has just come up.
                if ignoresTaps {
                    Color.clear
                        .contentShape(Rectangle())
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                        .zIndex(7)
                }
            }
            .onAppear {
                if geometry.size.width > 0, bannerHeight == nil { bannerHeight = reserved }
            }
        }
        .background(LF.pondBlue.ignoresSafeArea())
        .animation(.easeOut(duration: 0.18), value: overlay)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(mode == .endless ? "screen.rainplay" : "screen.play")
        .onAppear(perform: begin)
        .onChange(of: session.report) { _, report in
            guard let report = report else { return }
            Task { await handle(report) }
        }
        .onChange(of: overlay) { _, card in
            switch card {
            case .rescue, .lost, .win, .rainOver: break
            default: return
            }
            ignoresTaps = true
            Task {
                try? await Task.sleep(nanoseconds: 400_000_000)
                ignoresTaps = false
            }
        }
        .onChange(of: money.paywallRequest) { _, request in
            guard request == nil, let go = afterPaywall else { return }
            afterPaywall = nil
            go()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, overlay == .none, session.report == nil {
                overlay = .paused
            }
        }
    }

    private func pause() {
        guard overlay == .none, session.report == nil else { return }
        overlay = .paused
    }

    /// Gus talks along in the first three levels (screens 03-05). The booster row is hidden there.
    private var coachText: (String, String)? {
        guard mode == .journey, (1...3).contains(session.level), overlay == .none || overlay == .welcome,
              !LFPrefs.read(save).coachDone.contains(session.level), hud.moves <= 5, session.report == nil else { return nil }
        // Level 3 keeps its first sentence for two moves (R01 B-054).
        let first = hud.moves < (session.level == 3 ? 2 : 1)
        switch session.level {
        case 1: return (L(first ? "onb.1" : "onb.1b"), first ? "idle" : "wave")
        case 2: return (L(first ? "onb.2" : "onb.2b"), first ? "idle" : "wave")
        default: return (L(first ? "onb.3" : "onb.3b"), first ? "idle" : "wave")
        }
    }

    // MARK: Cards

    @ViewBuilder
    private var overlayView: some View {
        switch overlay {
        case .none:
            EmptyView()
        case .welcome:
            welcomeCard
        case .paused:
            pauseCard
        case .rescue:
            rescueCard
        case .lost:
            lostCard
        case .win(let end):
            LFWinView(end: end, level: level, mode: mode, dailyGrid: dailyGrid, dailyTitle: dailyTitle, shownCoins: shownCoins,
                      streak: LFPrefs.read(save).firstTryStreak, didDouble: didDouble, isBusy: isBusy,
                      next: next, double: { Task { await doubleCoins() } })
        case .rainOver(let end):
            rainOverCard(end)
        case .reminder(let end):
            reminderCard(end)
        case .unlock(let kind):
            LFUnlockCard(kind: kind, pieces: app.rules.boosterStartPieces) { overlay = .none }
        case .booster(let kind):
            boosterCard(kind)
        }
    }

    private var welcomeCard: some View {
        LFPopup {
            LFCard(title: L("onb.welcome.title")) {
                Image("gus_wave").resizable().scaledToFit().frame(width: 190).padding(.top, -12).accessibilityLabel(L("a11y.gus"))
                Text(L("onb.welcome.body"))
                    .font(LF.body(18, 600))
                    .padding(.vertical, 8)
                Button(L("onb.welcome.cta")) {
                    app.tapFeedback()
                    overlay = .none
                }
                .lfButton(.green, .big, wide: true)
                .accessibilityIdentifier("button.feed")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.onboarding")
    }

    private var pauseCard: some View {
        LFPopup {
            LFCard(title: L("pause.title"), tone: .blue, close: { overlay = .none }) {
                VStack(spacing: 9) {
                    LFToggleRow(title: L("pause.sound"), isOn: setting(\.soundOn), id: "toggle.sound")
                    LFToggleRow(title: L("pause.music"), isOn: setting(\.musicOn), id: "toggle.music")
                    LFToggleRow(title: L("pause.haptics"), isOn: setting(\.hapticsOn), id: "toggle.haptics")
                }
                Button(L("pause.resume")) { app.tapFeedback(); overlay = .none }
                    .lfButton(.green, .normal, wide: true)
                    .padding(.top, 14)
                    .accessibilityIdentifier("button.resume")
                HStack(spacing: 12) {
                    Button(L("pause.restart")) {
                        app.tapFeedback()
                        if mode == .journey { LFPrefs.change(save) { $0.firstTryStreak = 0 } }
                        app.replay(run)
                    }
                    .lfButton(.yellow, .normal, wide: true)
                    .accessibilityIdentifier("button.restart")
                    Button(L("pause.home")) {
                        app.tapFeedback()
                        if mode == .journey { LFPrefs.change(save) { $0.firstTryStreak = 0 } }
                        app.goHome()
                    }
                    .lfButton(.grey, .normal, wide: true)
                    .accessibilityIdentifier("button.leave")
                }
                .padding(.top, 6)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.pause")
    }

    /// From the board when it got stuck; a believable value in -preview cards.
    private var eatenShare: Double {
        if let outcome = PlayOutcome.last, outcome.mode == mode, outcome.level == session.level, outcome.stars == 0 {
            return outcome.share
        }
        return app.launch.isPreview ? 0.74 : 0
    }

    private var candiesLeft: Int {
        if let outcome = PlayOutcome.last, outcome.mode == mode, outcome.level == session.level, outcome.stars == 0 {
            return outcome.candiesLeft
        }
        return 48
    }

    private var rescueCard: some View {
        let isRain = mode == .endless
        let offer = rescueOffer ?? RescueOffer(canWatchAd: true, coinPrice: isRain ? nil : app.rules.rescueCoins, isRainKeepGoing: isRain)
        return LFPopup {
            LFCard(title: L("fail.title"), tone: .pink) {
                Image("gus_worry").resizable().scaledToFit().frame(width: 138).padding(.top, -14).accessibilityHidden(true)
                Text(L("fail.body")).font(LF.body(18, 600)).padding(.vertical, 4)
                if !isRain {
                    LFBar(value: eatenShare, height: 18, track: Color(lfHex: 0xE3D3AC))
                        .accessibilityLabel(L("a11y.progress", ["n": Int(eatenShare * 100)]))
                    Text(L("fail.left", ["n": candiesLeft]))
                        .font(LF.body(16, 600)).foregroundStyle(LF.inkSoft)
                        .padding(.top, 4).padding(.bottom, 10)
                }
                LFItemRow(image: "boost_lick", title: L(isRain ? "rain.more" : "fail.revive"), detail: L(isRain ? "rain.more.d" : "fail.revive.d")) {
                    Image("boost_pad").resizable().scaledToFit().frame(width: 52, height: 52).accessibilityHidden(true)
                }
                .padding(.bottom, 4)
                HStack(spacing: 12) {
                    if offer.canWatchAd {
                        Button { Task { await rescueWithAd() } } label: { LFLabel(text: L("common.free"), lead: .play) }
                            .lfButton(.pink, .normal, wide: true)
                            .accessibilityIdentifier("button.rescueAd")
                    }
                    if let price = offer.coinPrice {
                        Button { rescueWithCoins() } label: { LFLabel(text: "\(price)", lead: .image("coin")) }
                            .lfButton(.yellow, .normal, wide: true)
                            .accessibilityLabel("\(L("fail.revive")), \(L("a11y.coins", ["n": price]))")
                            .accessibilityIdentifier("button.rescueCoins")
                    }
                }
                .padding(.top, 12)
                Button(L("fail.giveup")) { Task { await finishFail() } }
                    .lfButton(.grey, .small, wide: true)
                    .padding(.top, 6)
                    .accessibilityIdentifier("button.giveup")
            }
            .disabled(isBusy)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.rescue")
    }

    private var lostCard: some View {
        LFPopup {
            LFCard(title: L("fail.lost.title"), tone: .pink) {
                Image("gus_worry").resizable().scaledToFit().frame(width: 150).padding(.top, -14).accessibilityHidden(true)
                Text(L("fail.lost.body", ["n": Int((eatenShare * 100).rounded())]))
                    .font(LF.body(18, 600)).padding(.vertical, 6)
                Button(L("common.retry")) { app.tapFeedback(); leaveResult { app.replay(run) } }
                    .lfButton(.green, .big, wide: true)
                    .padding(.top, 8)
                    .accessibilityIdentifier("button.retry")
                Button(L("common.home")) { app.tapFeedback(); leaveResult { app.goHome() } }
                    .lfButton(.blue, .normal, wide: true)
                    .padding(.top, 6)
                    .accessibilityIdentifier("button.home")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.lost")
    }

    private func rainOverCard(_ end: LFEnd) -> some View {
        LFPopup {
            LFCard(title: L("rain.over"), tone: .purple) {
                Image("trophy").resizable().scaledToFit().frame(width: 120).padding(.top, -6).accessibilityHidden(true)
                Text(L("rain.score")).font(LF.body(16, 600)).foregroundStyle(LF.inkSoft)
                Text(LFText.number(end.score))
                    .font(LF.font(52))
                    .monospacedDigit()
                    .accessibilityIdentifier("rain.score")
                if end.isNewBest {
                    Text(L("rain.newbest")).font(LF.font(22)).foregroundStyle(Color(lfHex: 0xB01A4C))
                } else {
                    Text("\(L("rain.best")): \(LFText.number(end.best))").font(LF.body(16, 600)).foregroundStyle(LF.inkSoft)
                }
                LFGain(image: "coin", text: "+\(end.coins)")
                    .padding(.top, 8)
                Button(L("common.retry")) { app.tapFeedback(); leaveResult { app.playRain() } }
                    .lfButton(.green, .big, wide: true)
                    .padding(.top, 12)
                    .accessibilityIdentifier("button.retry")
                Button(L("common.home")) { app.tapFeedback(); leaveResult { app.goHome() } }
                    .lfButton(.blue, .normal, wide: true)
                    .padding(.top, 6)
                    .accessibilityIdentifier("button.home")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.rainover")
    }

    private func reminderCard(_ end: LFEnd) -> some View {
        LFPopup {
            LFCard(title: L("daily.title"), tone: .blue) {
                Image("daily").resizable().scaledToFit().frame(width: 110).accessibilityHidden(true)
                Text(L("rem.title")).font(LF.body(18, 600)).padding(.vertical, 8)
                Button(L("rem.yes")) {
                    Task {
                        let isAllowed = await services.notifications.turnOn()
                        overlay = .win(end)
                        if !isAllowed { app.say(L("rem.denied")) }
                    }
                }
                .lfButton(.green, .normal, wide: true)
                .accessibilityIdentifier("button.remindYes")
                Button(L("rem.no")) {
                    services.notifications.declineReminder()
                    overlay = .win(end)
                }
                .lfButton(.grey, .normal, wide: true)
                .padding(.top, 6)
                .accessibilityIdentifier("button.remindNo")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.reminder")
    }

    /// Screen 26 by launch argument (in play the field shows its own offer card).
    private func boosterCard(_ kind: String) -> some View {
        let booster = FrogBooster(rawValue: kind) ?? .lick
        let price = money.price(of: booster)
        return LFPopup {
            LFCard(title: L("boost.\(booster.rawValue)"), tone: .blue, close: { overlay = .none }) {
                Image(booster.imageName).resizable().scaledToFit().frame(width: 128).padding(.top, -6).accessibilityHidden(true)
                Text(L("boost.\(booster.rawValue).d")).font(LF.body(18, 600)).padding(.vertical, 6)
                HStack(spacing: 12) {
                    Button { Task { await boosterWithAd(booster) } } label: { LFLabel(text: L("common.free"), lead: .play) }
                        .lfButton(.pink, .normal, wide: true)
                        .accessibilityIdentifier("button.boosterAd")
                    Button { boosterWithCoins(booster) } label: { LFLabel(text: "\(price)", lead: .image("coin")) }
                        .lfButton(.yellow, .normal, wide: true)
                        .accessibilityLabel("\(L("boost.\(booster.rawValue)")), \(L("a11y.coins", ["n": price]))")
                        .accessibilityIdentifier("button.boosterCoins")
                }
                .padding(.top, 8)
            }
            .disabled(isBusy)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.booster")
    }

    private func setting(_ path: WritableKeyPath<GameSettings, Bool>) -> Binding<Bool> {
        return Binding(
            get: { save.data.settings[keyPath: path] },
            set: { isOn in save.update { $0.settings[keyPath: path] = isOn } }
        )
    }

    // MARK: Flow

    private func begin() {
        guard !started else { return }
        started = true
        money.levelStarted(session)
        let counted = session.onMove
        let hud = self.hud
        session.onMove = { [weak hud] in
            counted?()
            hud?.moves += 1
        }
        services.haptics.prepare()
        app.track("level_start", ["mode": mode.rawValue, "level": String(session.level), "try": String(app.tries[session.level] ?? 1)])
        if mode == .daily {
            // The picture of the day that is played, also when midnight passes meanwhile.
            if let made = money.daily.level, money.daily.day == Int(session.seed) {
                dailyGrid = made.grid
                dailyTitle = made.title
            } else {
                let pictures = app.pictures
                let day = Int(session.seed)
                Task {
                    let made = await Task.detached(priority: .utility) { PictureGenerator.daily(pictures, day: day) }.value
                    dailyGrid = made.grid
                    dailyTitle = made.title
                }
            }
        }
        var card = run.startCard
        run.startCard = .none
        // The "new booster" card and its 2 free pieces (MoneyFlow pays them, once).
        if mode == .journey, let booster = money.grantUnlockPiecesIfDue(level: session.level), card == .none,
           !(app.launch.noIntro && app.launch.screen != nil) {
            card = .unlock(booster.rawValue)
        }
        show(card)
    }

    private func show(_ card: LFStartCard) {
        switch card {
        case .none, .twist: break
        case .welcome: overlay = .welcome
        case .pause: overlay = .paused
        case .rescue: overlay = .rescue
        case .lost: overlay = .lost
        case .reminder: overlay = .reminder(LFEnd(didWin: true, stars: 3, coins: app.rules.dailyPictureCoins, score: 0))
        case .win:
            let stars = max(1, min(3, app.launch.stars ?? 3))
            shownCoins = 35
            overlay = .win(LFEnd(didWin: true, stars: stars, coins: 35, score: 0, canDouble: true))
        case .rainOver:
            let score = 4830
            overlay = .rainOver(LFEnd(didWin: false, stars: 0, coins: min(app.rules.rainMaxCoins, score / max(1, app.rules.rainPointsPerCoin)),
                                      score: score, best: score))
        case .unlock(let kind):
            overlay = .unlock(kind)
        case .booster(let kind):
            overlay = .booster(kind)
        }
    }

    private func handle(_ report: PlaySession.Report) async {
        switch report {
        case .won(let stars, _):
            await finishWin(stars: stars)
        case .failed:
            // The play field has played the fail sound and the "stuck" vibration already.
            // The play field has already waited 1.1 s (FrogTiming.stuckToFail).
            if let offer = money.rescueOffer(session: session, padCount: PlayOutcome.last?.padCount) {
                rescueOffer = offer
                app.track("rescue_offer", ["mode": mode.rawValue, "level": String(session.level)])
                overlay = .rescue
            } else {
                await finishFail()
            }
        }
    }

    private func finishWin(stars: Int) async {
        // Sound and vibration of the win come from the play field.
        let stats = PlayOutcome.last?.stats ?? PlayStats()
        app.track("level_win", ["mode": mode.rawValue, "level": String(session.level), "stars": String(stars),
                                "seconds": String(session.secondsPlayed), "taps": String(stats.taps), "boosters": String(stats.boosters),
                                "rescues": String(stats.revives), "peak_pads": String(stats.peakPads)])
        if mode == .journey, session.level <= 3 { services.analytics.log(.tutorialStep(session.level)) }
        let gold = stats.gold
        if mode == .journey {
            LFPrefs.change(save) { prefs in
                prefs.firstTryStreak = session.revives == 0 ? prefs.firstTryStreak + 1 : 0
                if session.level <= 3, !prefs.coachDone.contains(session.level) { prefs.coachDone.append(session.level) }
            }
            if session.level >= 3 { save.update { $0.tutorialDone = true } }
        }
        // Coins, gifts and progress are saved at once. Then 0.85 s confetti (play), the ad if allowed, consent, the result.
        let end: LevelEnd = mode == .daily ? .dailyWon(stars: stars, goldCandies: gold)
            : .journeyWon(level: session.level, stars: stars, goldCandies: gold)
        let paid = money.payEnd(end, playedDay: mode == .daily ? Int(session.seed) : nil)
        try? await Task.sleep(nanoseconds: 850_000_000)
        let input = await money.showEnd(paid, willShowAd: drawCurtain)
        result = input
        shownCoins = input.coins
        let shown = LFEnd(didWin: true, stars: stars, coins: input.coins, score: 0, canDouble: input.canDoubleCoins)
        if mode == .daily, services.notifications.shouldOfferReminder() {
            overlay = .reminder(shown)
        } else {
            overlay = .win(shown)
        }
        endingShown()
        askForReviewIfRight(stars: stars, sawAd: input.sawAd)
    }

    private func finishFail() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        var reported = 0
        if case .some(.failed(let value)) = session.report { reported = value }
        let score = max(reported, PlayOutcome.last?.stats.score ?? 0)
        app.track("level_fail", ["mode": mode.rawValue, "level": String(session.level), "seconds": String(session.secondsPlayed),
                                 "part_eaten": String(Int(((PlayOutcome.last?.share ?? 0) * 100).rounded())),
                                 "candies_left": String(PlayOutcome.last?.candiesLeft ?? 0)])
        if mode == .journey { LFPrefs.change(save) { $0.firstTryStreak = 0 } }
        let end: LevelEnd
        switch mode {
        case .journey: end = .journeyLost(level: session.level)
        case .daily: end = .dailyLost
        case .endless: end = .rainOver(score: score, waves: PlayOutcome.last?.waves ?? 1)
        }
        let input = await money.levelEnded(end, willShowAd: drawCurtain)
        result = input
        if mode == .endless {
            overlay = .rainOver(LFEnd(didWin: false, stars: 0, coins: input.coins, score: score,
                                      isNewBest: input.isNewBest, best: input.rainBest ?? score, canDouble: input.canDoubleCoins))
        } else {
            overlay = .lost
        }
        endingShown()
    }

    /// Right before an ad opens. The curtain must be on screen by then: while an ad covers the app nothing is drawn,
    /// and a curtain put up during the ad would only fade in when the ad is already going away.
    private func drawCurtain() async {
        showsCurtain = true
        try? await Task.sleep(nanoseconds: 120_000_000)
    }

    /// The result fades in (0.18 s) over the curtain. Then the curtain can go.
    private func endingShown() {
        guard showsCurtain else { return }
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            showsCurtain = false
        }
    }

    private func rescueWithAd() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let outcome = await money.rescueWithAd(session: session, padCount: PlayOutcome.last?.padCount)
        if outcome == .earned {
            overlay = .none
        } else if let key = outcome.messageKey {
            app.say(L(key))
        }
    }

    private func rescueWithCoins() {
        // A second tap while the card fades out: already paid, no "Not enough coins" (R01 B-046).
        guard overlay == .rescue else { return }
        app.tapFeedback()
        if money.rescueWithCoins(session: session, padCount: PlayOutcome.last?.padCount) {
            overlay = .none
        } else {
            app.say(L("common.nocoins"))
        }
    }

    private func boosterWithAd(_ booster: FrogBooster) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let outcome = await money.boosterWithAd(booster)
        if outcome == .earned {
            overlay = .none
        } else if let key = outcome.messageKey {
            app.say(L(key))
        }
    }

    private func boosterWithCoins(_ booster: FrogBooster) {
        app.tapFeedback()
        if money.buyBooster(booster) {
            services.audio.play(.coin)
            overlay = .none
        } else {
            app.say(L("common.nocoins"))
        }
    }

    private func doubleCoins() async {
        guard !isBusy, !didDouble, !isLeaving else { return }
        guard let input = result else {
            // -preview result card without a real level end.
            app.say(L("pay.demo"))
            return
        }
        isBusy = true
        defer { isBusy = false }
        let outcome = await money.doubleCoins(input)
        if outcome == .earned {
            didDouble = true
            services.audio.play(.coin)
            shownCoins = input.coins * 2
        } else if let key = outcome.messageKey {
            app.say(L(key))
        }
    }

    /// Every way out of a result card. First the consent questions, if they are due (R02-01), then the No-Ads Pass, once
    /// after the third full screen ad, over the result (R02-02). Only when it is closed the game goes on.
    private func leaveResult(_ go: @escaping () -> Void) {
        guard !isLeaving, !isBusy else { return }
        isLeaving = true
        Task {
            await services.askConsentIfDue(currentLevel: session.journeyLevel)
            guard result?.opensPaywall == true else {
                go()
                return
            }
            result?.opensPaywall = false
            afterPaywall = go
            app.openPaywall(from: .afterAds)
        }
    }

    private func next() {
        app.tapFeedback()
        leaveResult { goNext() }
    }

    private func goNext() {
        app.clearTryHat()   // "Try once" is for one level (R01 B-010)
        if let gift = result?.gift {
            // Every 50th level is also a gift level: show the gift over the map of the new world.
            if mode == .journey, session.level % 50 == 0, session.level < app.levelCount { app.goMap() } else { app.goHome() }
            app.sheet = .gift(.level(gift))
            return
        }
        guard mode == .journey else {
            app.goHome()
            return
        }
        let number = session.level
        if number >= app.levelCount {
            app.goHome()
        } else if number >= 3, number % 50 == 0 {
            app.goMap()
        } else {
            app.play(level: number + 1)
        }
    }

    private func askForReviewIfRight(stars: Int, sawAd: Bool) {
        guard mode == .journey, !app.launch.isPreview else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let facts = ReviewPrompt.Facts(
            didWin: true,
            stars: stars,
            level: session.level,
            dayNumber: DayClock.dayNumber(of: Date(), installedAt: save.data.installedAt),
            adWasJustShown: sawAd,
            lastAskedAt: save.data.lastReviewAskAt,
            lastAskedVersion: save.data.lastReviewVersion,
            currentVersion: version,
            now: Date()
        )
        guard ReviewPrompt.shouldAsk(facts, rules: services.config.values.review) else { return }
        save.update { data in
            data.lastReviewAskAt = Date()
            data.lastReviewVersion = version
        }
        services.analytics.log(.reviewAsked(level: session.level))
        requestReview()
    }
}

// MARK: - Coach bubble (screens 03-05)

private struct LFCoachBubble: View {
    let text: String
    let pose: String

    var body: some View {
        HStack(spacing: 8) {
            Image("gus_\(pose)").resizable().scaledToFit().frame(width: 78).padding(.vertical, -10).accessibilityHidden(true)
            Text(text)
                .font(LF.body(LF.isShortPhone ? 16 : 18, 700))
                .foregroundStyle(LF.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 20).fill(Color(lfHex: 0xFFFDF6))
                        .background(RoundedRectangle(cornerRadius: 20).fill(Color(lfHex: 0xD8C79A)).offset(y: 5))
                        .shadow(color: Color(lfHex: 0x041832, alpha: 0.3), radius: 10, y: 12)
                )
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("coach")
    }
}

// MARK: - Win (screen 13)

private struct LFWinView: View {
    @EnvironmentObject private var app: LFApp
    let end: LFEnd
    let level: FrogLevel?
    let mode: GameMode
    let dailyGrid: [String]?
    let dailyTitle: String?
    let shownCoins: Int
    let streak: Int
    let didDouble: Bool
    let isBusy: Bool
    let next: () -> Void
    let double: () -> Void

    @State private var spin = false
    @State private var appeared = false

    private var title: String {
        let titles = ["win.title", "win.title2", "win.title3"]
        return L(titles[(level?.id ?? 0) % 3])
    }

    private var grid: [String]? {
        return level?.grid ?? dailyGrid
    }

    var body: some View {
        GeometryReader { geometry in
            let short = geometry.size.height < 720
            ZStack {
                RadialGradient(colors: [Color(lfHex: 0x14608C, alpha: 0.72), Color(lfHex: 0x08143C, alpha: 0.9)],
                               center: UnitPoint(x: 0.5, y: 0.38), startRadius: 10, endRadius: geometry.size.height * 0.5)
                    .ignoresSafeArea()
                LFRays()
                    .frame(width: 1200, height: 1200)
                    .mask(RadialGradient(colors: [.black, .clear], center: .center, startRadius: 120, endRadius: 600))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .position(x: geometry.size.width / 2, y: geometry.size.height * 0.4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    Text(title)
                        .font(LF.font(short ? 36 : 44))
                        .foregroundStyle(Color.white)
                        .lfStroke(Color(lfHex: 0x7A1A52), width: 3.5)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("win.title")
                    HStack(alignment: .bottom, spacing: -6) {
                        ForEach(1...3, id: \.self) { index in
                            let size: CGFloat = (index == 2 ? 100 : 80) * (short ? 0.8 : 1)
                            ZStack {
                                Image("star_empty").resizable().scaledToFit()
                                if index <= end.stars {
                                    Image("star").resizable().scaledToFit()
                                        .scaleEffect(appeared || app.isCalm ? 1 : 2.4)
                                        .opacity(appeared ? 1 : 0)
                                        .animation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.35 + Double(index) * 0.22), value: appeared)
                                }
                            }
                            .frame(width: size, height: size)
                            .rotationEffect(.degrees(index == 1 ? -10 : (index == 3 ? 10 : 0)))
                        }
                    }
                    .frame(height: short ? 74 : 92)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("a11y.stars", ["n": end.stars]))
                    .accessibilityIdentifier("win.stars")
                    if let grid = grid {
                        let columns = CGFloat(grid.first?.count ?? 1)
                        let rows = CGFloat(max(1, grid.count))
                        let width = min(geometry.size.width * (short ? 0.36 : 0.52), (short ? 150 : 236) * columns / rows)
                        LFFramedPicture(key: level.map { "L\($0.id)" } ?? "daily", grid: grid, width: width)
                            .overlay(alignment: .bottomTrailing) {
                                Image("gus_jump").resizable().scaledToFit().frame(width: short ? 92 : 158)
                                    .offset(x: short ? 46 : 40, y: short ? 14 : 30)
                                    .accessibilityHidden(true)
                            }
                            .padding(.top, 10)
                            .accessibilityLabel(level?.title ?? L("play.daily"))
                    }
                    Text(level?.title ?? dailyTitle ?? L("play.daily"))
                        .font(LF.font(22))
                        .foregroundStyle(Color.white)
                        .shadow(color: Color.black.opacity(0.5), radius: 4, y: 2)
                        .padding(.top, short ? 8 : 14)
                    Text(mode == .journey && streak > 1 ? L("win.streak", ["n": streak]) : L("win.stars\(end.stars)"))
                        .font(LF.body(16, 600))
                        .foregroundStyle(Color(lfHex: 0xD5ECFF))
                    if end.coins > 0 {
                        LFGain(image: "coin", text: "\(shownCoins)", size: short ? 26 : 30)
                            .padding(.top, short ? 5 : 10)
                            .accessibilityLabel(L("a11y.coins", ["n": shownCoins]))
                            .accessibilityIdentifier("win.coins")
                    }
                    VStack(spacing: short ? 7 : 10) {
                        Button(L("common.next"), action: next)
                            .lfButton(.green, .big, wide: true)
                            .accessibilityIdentifier("button.next")
                        if end.canDouble {
                            Button(action: double) { LFLabel(text: L("win.double"), lead: .play) }
                                .lfButton(.pink, .normal, wide: true)
                                .disabled(didDouble || isBusy)
                                .accessibilityIdentifier("button.double")
                        }
                    }
                    .frame(width: min(300, geometry.size.width * 0.82))
                    .padding(.top, short ? 8 : 14)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.win")
        .onAppear {
            appeared = true
            if !app.isCalm && !app.launch.isPreview {
                withAnimation(.linear(duration: 40).repeatForever(autoreverses: false)) { spin = true }
            }
            for index in 1...max(1, end.stars) where index <= end.stars {
                Task {
                    try? await Task.sleep(nanoseconds: UInt64(350 + index * 220) * 1_000_000)
                    app.services.audio.play(index == 1 ? .star1 : (index == 2 ? .star2 : .star3))
                    app.services.haptics.thump()
                }
            }
        }
    }
}

// MARK: - New booster (screen 27)

struct LFUnlockCard: View {
    @EnvironmentObject private var app: LFApp
    let kind: String
    let pieces: Int
    let done: () -> Void
    @State private var bob = false

    var body: some View {
        let booster = FrogBooster(rawValue: kind) ?? .shuffle
        LFPopup(sound: .unlock) {
            LFCard(title: L("boost.new"), tone: .purple) {
                Image(booster.imageName).resizable().scaledToFit().frame(width: 140)
                    .offset(y: bob ? -6 : 0)
                    .padding(.top, -4)
                    .accessibilityHidden(true)
                Text(L("boost.\(booster.rawValue)")).font(LF.body(24, 800)).padding(.bottom, 2)
                Text(L("boost.\(booster.rawValue).d")).font(LF.body(18, 600))
                Text(L("boost.gift", ["n": pieces])).font(LF.body(16, 600)).foregroundStyle(LF.inkSoft).padding(.vertical, 8)
                Button(L("common.gotit"), action: done)
                    .lfButton(.green, .normal, wide: true)
                    .accessibilityIdentifier("button.gotit")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.unlock")
        .onAppear {
            guard !app.isCalm else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { bob = true }
        }
    }
}
