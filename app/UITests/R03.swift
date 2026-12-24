import StoreKitTest
import XCTest

/// Round R03: the uncut film and everything RETEST.md calls "possible without a phone".
@MainActor
final class R03: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }
    override func tearDown() async throws { Review.stopRecording() }

    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func label(_ app: XCUIApplication, _ id: String) -> String {
        let element = Review.el(app, id)
        return element.exists ? element.label : "-"
    }

    /// Live app (no -preview): real save, Google test ads.
    private func live(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = extra; app.launch(); return app
    }

    private func has(_ app: XCUIApplication, _ text: String) -> Bool {
        return app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
    }

    /// Google's form and Apple's question. Returns what came.
    @discardableResult
    private func answerQuestions(_ app: XCUIApplication, wait: TimeInterval = 8) -> String {
        var seen: [String] = []
        let agree = app.buttons["Consent"].firstMatch
        let end = Date().addingTimeInterval(wait)
        while Date() < end {
            if agree.exists, agree.frame.minY > 0, agree.frame.minX >= 0, !seen.contains("consent form") {
                Thread.sleep(forTimeInterval: 1.5); UITestKit.shot("question-1", in: self)
                agree.tap(); seen.append("consent form"); Review.note("consent form answered"); Thread.sleep(forTimeInterval: 1)
            }
            let deny = springboard.buttons["Ask App Not to Track"].firstMatch
            if deny.exists { Thread.sleep(forTimeInterval: 1); deny.tap(); seen.append("tracking"); Review.note("tracking question answered"); break }
            Thread.sleep(forTimeInterval: 0.4)
        }
        return seen.joined(separator: " + ")
    }

    // MARK: A. One uncut film, new install to level 10, only with Next

    func testFilm() {
        Review.startRecording("A-new-install-to-level-10")
        let app = live()
        for n in 1...9 {
            _ = Review.el(app, "lane.0").waitForExistence(timeout: 20)
            Thread.sleep(forTimeInterval: 1.2)
            let cards = Review.ids(app).filter { ["screen.twist", "screen.unlock"].contains($0) }
            if !cards.isEmpty { UITestKit.shot("film-level-\(n)-card", in: self) }
            Review.closeIntroCards(app)
            Review.note("level \(n) (\(label(app, "play.title")))")
            Review.play(app, ReviewSolutions.levels[n]!.taps)
            let card = Review.waitForResult(app, limit: 60, in: self)
            Review.fact("film level \(n): \(card ?? "none"), title \(label(app, "play.title"))")
            guard card == "screen.win" else { return }
            Thread.sleep(forTimeInterval: 2)
            if n == 3 { UITestKit.shot("film-level-3-stars", in: self) }
            Review.tap(app, "button.next")
            if n == 3 { Review.fact("film, Next after level 3: \(answerQuestions(app, wait: 12))") }
            Thread.sleep(forTimeInterval: 1.2)
            if Review.ids(app).contains("screen.paywall") {
                Thread.sleep(forTimeInterval: 1); UITestKit.shot("film-pass-after-level-\(n)", in: self)
                Review.fact("film: pass after level \(n), under it: win card \(Review.el(app, "screen.win").exists), title \(label(app, "play.title"))")
                Review.tap(app, "button.close")
            }
        }
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15); Thread.sleep(forTimeInterval: 2)
        Review.fact("film ends in: \(label(app, "play.title"))")
        Review.stopRecording()
    }

    // MARK: Store (Products.storekit, no account needed)

    func testStore() throws {
        let session = try SKTestSession(configurationFileNamed: "Products")
        session.resetToDefaultState(); session.clearTransactions(); session.disableDialogs = true
        Review.startRecording("store")
        let pass = "lv.licketyfrogs.app.pass.yearly"
        var app = live(["-finished", "20"])
        Review.tap(app, "tab.shop", wait: 25); Thread.sleep(forTimeInterval: 3)
        UITestKit.shot("store-before", in: self)
        Review.fact("shop: badge Free 7d \(has(app, "Free 7d")), pack 1 \(label(app, "shop.pack.1")), coins \(label(app, "button.coins"))")
        Review.tap(app, "shop.pack.1"); Thread.sleep(forTimeInterval: 3)
        UITestKit.shot("store-coins-bought", in: self)
        Review.fact("coins bought: text \(label(app, "toast")), transactions \(session.allTransactions().count)")
        Review.tap(app, "button.pass"); Thread.sleep(forTimeInterval: 2)
        UITestKit.shot("store-pass", in: self)
        Review.fact("pass screen: button \(label(app, "button.subscribe")), badge 58 \(has(app, "58")), badge 62 \(has(app, "62"))")
        Review.tap(app, "button.subscribe"); Thread.sleep(forTimeInterval: 4)
        UITestKit.shot("store-pass-bought", in: self)
        Review.fact("pass bought: transactions \(session.allTransactions().map { $0.productIdentifier }), text \(label(app, "toast"))")
        if Review.ids(app).contains("screen.gift") { UITestKit.shot("store-pass-gift", in: self); Review.tap(app, "button.claim"); Thread.sleep(forTimeInterval: 1) }
        Review.tap(app, "tab.hats"); Thread.sleep(forTimeInterval: 1); app.swipeUp(); Thread.sleep(forTimeInterval: 0.8)
        Review.tap(app, "hat.crown.wear"); Thread.sleep(forTimeInterval: 0.8); UITestKit.shot("store-crown", in: self)
        Review.tap(app, "tab.pond"); Thread.sleep(forTimeInterval: 1.5)
        if Review.ids(app).contains("screen.gift") { Review.tap(app, "button.claim"); Thread.sleep(forTimeInterval: 1) }
        UITestKit.shot("store-home-with-pass", in: self)
        Review.fact("home with pass: No ads tile \(Review.el(app, "button.noads").exists)")
        // The pass ends.
        try session.expireSubscription(productIdentifier: pass)
        Thread.sleep(forTimeInterval: 1); app.terminate(); app = live()
        _ = Review.el(app, "screen.home").waitForExistence(timeout: 25); Thread.sleep(forTimeInterval: 3)
        UITestKit.shot("store-home-pass-ended", in: self)
        Review.fact("pass ended: No ads tile \(Review.el(app, "button.noads").exists)")
        Review.tap(app, "tab.shop"); Thread.sleep(forTimeInterval: 2.5); UITestKit.shot("store-shop-pass-ended", in: self)
        Review.fact("shop after the trial is used up: badge Free 7d \(has(app, "Free 7d"))")
        Review.tap(app, "button.pass"); Thread.sleep(forTimeInterval: 1.5)
        Review.fact("pass screen after the trial: button \(label(app, "button.subscribe"))"); UITestKit.shot("store-pass-again", in: self)
        Review.tap(app, "button.close"); Thread.sleep(forTimeInterval: 0.8)
        Review.tap(app, "tab.hats"); Thread.sleep(forTimeInterval: 1); app.swipeUp(); Thread.sleep(forTimeInterval: 0.8)
        UITestKit.shot("store-crown-pass-ended", in: self)
        Review.fact("crown after the pass: worn \(Review.el(app, "hat.crown.worn").exists), needs pass \(Review.el(app, "hat.crown.pass").exists)")
        // Remove ads forever, then Restore on a "new phone" (new save is not possible here, so only that Restore answers).
        Review.tap(app, "tab.shop"); Thread.sleep(forTimeInterval: 1); app.swipeUp()
        Review.tap(app, "shop.removeads"); Thread.sleep(forTimeInterval: 3)
        Review.fact("remove ads: text \(label(app, "toast")), No ads row left \(Review.el(app, "shop.removeads").exists)")
        Review.tap(app, "tab.pond"); Review.tap(app, "button.settings"); Review.tap(app, "button.restore"); Thread.sleep(forTimeInterval: 2.5)
        Review.fact("restore: \(label(app, "toast"))"); UITestKit.shot("store-restore", in: self)
        Review.stopRecording()
    }

    // MARK: Ads

    /// B-041 (60 coins), B-011 (an ad that is too old), B-002 (app open ad). Google test ads only.
    func testAds() {
        Review.startRecording("ads")
        let app = live(["-finished", "6", "-installedDaysAgo", "1", "-rewardLife", "120", "-config", "{\"ads\":{\"appOpenAwaySeconds\":60}}"])
        Review.tap(app, "tab.shop", wait: 25); Thread.sleep(forTimeInterval: 1.5)
        let first = label(app, "shop.coins")
        Review.fact("coins at the start: \(coins(app)) \(first)")
        Review.tap(app, "shop.free")
        Review.fact("questions: \(answerQuestions(app, wait: 10))")
        watchReward(app, "ads-reward-1")
        Review.fact("after the first reward ad: \(coins(app)), text \(label(app, "toast"))")
        UITestKit.shot("ads-coins-after", in: self)
        // B-011: 3 minutes, the ad loaded meanwhile is older than its 120 s.
        Review.note("waiting 3 minutes with an ad that lives 120 s")
        Thread.sleep(forTimeInterval: 185)
        Review.tap(app, "shop.free"); Thread.sleep(forTimeInterval: 2.5)
        let isAd = !Review.ids(app).contains("screen.shop")
        Review.fact("tap after 3 minutes: ad on screen after 2.5 s \(isAd), text \(label(app, "toast"))")
        UITestKit.shot("ads-after-3-minutes", in: self)
        if isAd { watchReward(app, "ads-reward-2") }
        Review.fact("after the second reward ad: \(coins(app))")
        // B-002: a move, then 75 s away.
        Review.tap(app, "tab.pond"); Review.tap(app, "button.play"); Thread.sleep(forTimeInterval: 1.5)
        Review.closeIntroCards(app)
        if let point = Review.lanePoints(app).first { Review.tap(app, at: point) }
        Thread.sleep(forTimeInterval: 2)
        Review.note("app to the background for 75 s"); XCUIDevice.shared.press(.home); Thread.sleep(forTimeInterval: 75)
        app.activate(); Thread.sleep(forTimeInterval: 4)
        UITestKit.shot("ads-app-open", in: self)
        Review.fact("back after 75 s: ad covers the game \(!Review.ids(app).contains("screen.play"))")
        for _ in 0..<12 where !Review.ids(app).contains("screen.play") {
            let close = ["Continue to app", "Close Advertisement", "Close Ad", "Close"].lazy.map { app.buttons[$0].firstMatch }.first { $0.exists }
            if let close = close { close.tap() } else { corner(app) }
            Thread.sleep(forTimeInterval: 1.5)
        }
        Thread.sleep(forTimeInterval: 1); UITestKit.shot("ads-app-open-closed", in: self)
        Review.fact("app open ad closed, pause card: \(Review.el(app, "screen.pause").exists)")
        Review.stopRecording()
    }

    private func coins(_ app: XCUIApplication) -> String {
        let found = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES '^[0-9 \u{2009}]+( coins)?$'")).allElementsBoundByIndex.prefix(3).map { $0.label }
        return found.joined(separator: " | ")
    }

    /// Google's test video shows its close button at the top right when the reward is granted.
    private func corner(_ app: XCUIApplication) {
        let size = app.windows.firstMatch.frame.size
        Review.tap(app, at: CGPoint(x: size.width - 24, y: 70))
    }

    private func watchReward(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 6); UITestKit.shot(name, in: self)
        Thread.sleep(forTimeInterval: 30)
        let end = Date().addingTimeInterval(50)
        while Date() < end, !Review.ids(app).contains("screen.shop") {
            if app.state != .runningForeground { app.activate() }
            corner(app); Thread.sleep(forTimeInterval: 2)
        }
        Review.note("reward ad closed"); Thread.sleep(forTimeInterval: 0.8)
    }

    // MARK: Consent

    /// R02-05: Google does not answer. Stars, Next, and level 4 must start within about 6 s.
    func testNoAnswer() {
        Review.startRecording("no-answer-from-google")
        let app = live(["-noConsentAnswer", "600"])
        for n in 1...3 {
            _ = Review.el(app, "lane.0").waitForExistence(timeout: 25); Thread.sleep(forTimeInterval: 1.2)
            Review.closeIntroCards(app)
            Review.play(app, ReviewSolutions.levels[n]!.taps)
            _ = Review.waitForResult(app, limit: 40, in: self); Thread.sleep(forTimeInterval: 1.2)
            Review.tap(app, "button.next"); let from = Date()
            while Date().timeIntervalSince(from) < 20, !label(app, "play.title").contains("Level \(n + 1)") { Thread.sleep(forTimeInterval: 0.1) }
            Review.fact("no answer, Next after level \(n): next level after \(String(format: "%.1f", Date().timeIntervalSince(from))) s")
        }
        Review.stopRecording()
    }

    /// R02-05: a player who only plays Candy Rain is asked after three runs.
    func testRainPlayer() {
        Review.startRecording("rain-player")
        let app = live()
        Review.tap(app, "button.feed", wait: 25); Thread.sleep(forTimeInterval: 1)
        Review.tap(app, "button.pause"); Review.tap(app, "button.leave"); Thread.sleep(forTimeInterval: 1)
        Review.tap(app, "button.rain"); Thread.sleep(forTimeInterval: 0.8); Review.tap(app, "button.startRain")
        for run in 1...3 {
            loseRain(app)
            UITestKit.shot("rain-player-\(run)", in: self)
            Review.tap(app, "button.retry")
            Review.fact("rain run \(run), Try again: questions \(answerQuestions(app, wait: run == 3 ? 12 : 3))")
        }
        Review.stopRecording()
    }

    /// Fills the pads with one color until the pond is full, then gives up.
    private func loseRain(_ app: XCUIApplication) {
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15); Thread.sleep(forTimeInterval: 1)
        let points = Review.lanePoints(app)
        for turn in 0..<150 {
            var labels: [String: String] = [:]
            if let root = try? app.snapshot() {
                func walk(_ node: XCUIElementSnapshot) { if !node.identifier.isEmpty { labels[node.identifier] = node.label }; node.children.forEach(walk) }
                walk(root)
            }
            if labels["screen.rainover"] != nil { return }
            if labels["screen.rescue"] != nil {
                if turn % 1 == 0 { UITestKit.shot("rain-keep-going", in: self) }
                Review.tap(app, "button.giveup"); _ = Review.waitForResult(app, limit: 40, in: self); return
            }
            let waiting = Set((0..<7).compactMap { labels["pad.\($0)"]?.components(separatedBy: ": ").last }.filter { $0 != "-" }.compactMap { $0.components(separatedBy: " ").first })
            let line = points.indices.first { waiting.contains(labels["lane.\($0)"]?.components(separatedBy: ": ").last?.components(separatedBy: " ").first ?? "") } ?? turn % max(1, points.count)
            if points.indices.contains(line) { Review.tap(app, at: points[line]) }
        }
    }

    // MARK: Small ones

    func testStreak() {
        Review.startRecording("streak-after-rain")
        let app = UITestKit.launch(["-screen", "play", "-level", "9"])
        for n in [9, 10] {
            _ = Review.el(app, "lane.0").waitForExistence(timeout: 15); Thread.sleep(forTimeInterval: 1.2); Review.closeIntroCards(app)
            Review.play(app, ReviewSolutions.levels[n]!.taps); _ = Review.waitForResult(app, limit: 30, in: self); Thread.sleep(forTimeInterval: 1)
            Review.fact("level \(n): streak 2 on screen \(has(app, "First try streak: 2"))")
            Review.tap(app, "button.next"); Thread.sleep(forTimeInterval: 1)
        }
        Review.tap(app, "button.claim"); Thread.sleep(forTimeInterval: 1)
        Review.tap(app, "button.rain"); Thread.sleep(forTimeInterval: 0.8); Review.tap(app, "button.startRain"); loseRain(app)
        Review.tap(app, "button.home"); Thread.sleep(forTimeInterval: 1.5)
        if Review.ids(app).contains("screen.paywall") { Review.tap(app, "button.close"); Thread.sleep(forTimeInterval: 1) }
        Review.tap(app, "button.play")
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15); Thread.sleep(forTimeInterval: 1.2); Review.closeIntroCards(app)
        Review.play(app, ReviewSolutions.levels[11]!.taps); _ = Review.waitForResult(app, limit: 30, in: self); Thread.sleep(forTimeInterval: 1)
        UITestKit.shot("streak-3", in: self)
        Review.fact("level 11 after a lost rain: streak 3 on screen \(has(app, "First try streak: 3"))")
        Review.stopRecording()
    }

    /// How much of the screen changes within 0.6 s.
    private func movement() -> Int {
        func pixels() -> [UInt8] {
            guard let image = XCUIScreen.main.screenshot().image.cgImage else { return [] }
            var data = [UInt8](repeating: 0, count: 120 * 240)
            CGContext(data: &data, width: 120, height: 240, bitsPerComponent: 8, bytesPerRow: 120, space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: 120, height: 240))
            return data
        }
        var most = 0
        for _ in 0..<3 { let a = pixels(); Thread.sleep(forTimeInterval: 0.6); most = max(most, zip(a, pixels()).filter { abs(Int($0) - Int($1)) > 6 }.count) }
        return most
    }

    func testCalmAndNumbers() {
        for calm in [false, true] {
            let app = UITestKit.launch(["-screen", "settings", "-level", "10"])
            _ = Review.el(app, "toggle.calm").waitForExistence(timeout: 15); Thread.sleep(forTimeInterval: 1)
            if calm { Review.tap(app, "toggle.calm") }
            Review.tap(app, "button.close"); Thread.sleep(forTimeInterval: 0.8); Review.tap(app, "button.play")
            _ = Review.el(app, "lane.0").waitForExistence(timeout: 15); Thread.sleep(forTimeInterval: 1.2); Review.closeIntroCards(app)
            Review.play(app, ReviewSolutions.levels[10]!.taps); _ = Review.waitForResult(app, limit: 30, in: self); Thread.sleep(forTimeInterval: 2.5)
            let win = movement()
            Review.tap(app, "button.next"); Thread.sleep(forTimeInterval: 2)
            if Review.ids(app).contains("screen.paywall") { Review.tap(app, "button.close"); Thread.sleep(forTimeInterval: 1.5) }
            Review.fact("calm motion \(calm): moving points on the win card \(win), on the gift card \(movement()) (\(Review.el(app, "screen.gift").exists))")
            app.terminate()
        }
        // B-043: 20 points for a candy.
        for points in [10, 20] {
            let app = UITestKit.launch(["-screen", "rainplay", "-config", "{\"game\":{\"rainPointsPerCandy\":\(points)}}"])
            let lanes = Review.lanePoints(app); Thread.sleep(forTimeInterval: 1)
            let first = label(app, "lane.0")
            if let lane = lanes.first { Review.tap(app, at: lane) }
            Review.waitSettled()
            Review.fact("\(points) points for a candy: \(first) -> bar says \(label(app, "play.title")), pad \(label(app, "pad.0"))")
            app.terminate()
        }
        // B-044 and B-046: hint without a way, a hat bought with two fast taps.
        var app = UITestKit.launch(["-screen", "play", "-level", "30", "-nointro", "-coins", "2480"])
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15)
        Review.tap(app, "booster.hint"); Review.tap(app, "button.coins", wait: 2); Thread.sleep(forTimeInterval: 0.6)
        Review.play(app, "22332"); Review.tap(app, "booster.hint"); Thread.sleep(forTimeInterval: 0.9)
        Review.fact("hint before the loss: \(label(app, "play.toast"))"); UITestKit.shot("hint-no-way", in: self)
        app.terminate()
        app = UITestKit.launch(["-screen", "hats", "-coins", "2480"])
        _ = Review.el(app, "hat.party.buy").waitForExistence(timeout: 15); Thread.sleep(forTimeInterval: 1)
        Review.el(app, "hat.party.buy").doubleTap(); Thread.sleep(forTimeInterval: 1.2)
        Review.fact("hat for 600 with a double tap: coins \(label(app, "button.coins")) \(coins(app))"); UITestKit.shot("hat-double-tap", in: self)
        app.terminate()
    }

    /// Pictures that changed in this round, on every size.
    func testPictures() {
        for (name, args, id) in [("14_rescue_offer", ["-screen", "rescue", "-level", "30"], "screen.rescue"), ("18_candy_rain_play", ["-screen", "rainplay"], "screen.rainplay"),
                                 ("21_hats", ["-screen", "hats"], "screen.hats"), ("22_shop", ["-screen", "shop"], "screen.shop"),
                                 ("26_booster_offer", ["-screen", "booster", "-kind", "lick", "-level", "28"], "screen.booster")] {
            let app = UITestKit.launch(args)
            _ = Review.el(app, id).waitForExistence(timeout: 20); Thread.sleep(forTimeInterval: 1.6)
            UITestKit.shot(name, in: self); app.terminate()
        }
        let app = UITestKit.launch(["-screen", "rainplay"])
        loseRainUntilCard(app); UITestKit.shot("rain-keep-going", in: self)
    }

    private func loseRainUntilCard(_ app: XCUIApplication) {
        let points = Review.lanePoints(app); Thread.sleep(forTimeInterval: 1)
        for turn in 0..<150 {
            if turn % 3 == 0, Review.ids(app).contains("screen.rescue") { Thread.sleep(forTimeInterval: 1); return }
            let waiting = Set((0..<6).map { label(app, "pad.\($0)").components(separatedBy: ": ").last?.components(separatedBy: " ").first ?? "" })
            let line = points.indices.first { waiting.contains(label(app, "lane.\($0)").components(separatedBy: ": ").last?.components(separatedBy: " ").first ?? "x") } ?? turn % max(1, points.count)
            if !Review.ids(app).contains("screen.rescue"), points.indices.contains(line) { Review.tap(app, at: points[line]) }
        }
    }
}
