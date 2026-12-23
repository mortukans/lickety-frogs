import XCTest

/// R01 recordings. Real app, real speed, real touches sent by XCUITest.
@MainActor
final class ReviewVideos: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }
    override func tearDown() async throws { Review.stopRecording() }

    private func solution(_ n: Int) -> String { return ReviewSolutions.levels[n]?.taps ?? "" }

    /// Plays one level in a running app and leaves the result card closed. False when something got stuck.
    private func playLevel(_ app: XCUIApplication, _ n: Int, next: Bool = true, consent: Bool = false) -> Bool {
        // Really on level n? A result, gift or pass card of the level before may still be up.
        for _ in 0..<8 {
            let now = Review.ids(app)
            if now.contains("screen.paywall") { Review.tap(app, "button.close"); Thread.sleep(forTimeInterval: 1); continue }
            if now.contains("screen.gift") { Review.tap(app, "button.claim"); Thread.sleep(forTimeInterval: 1); continue }
            if now.contains("screen.win") { Review.tap(app, "button.next"); Thread.sleep(forTimeInterval: 1.5); continue }
            if now.contains("screen.home") { Review.tap(app, "button.play"); Thread.sleep(forTimeInterval: 1.5); continue }
            let title = Review.el(app, "play.title").label
            if now.contains("lane.0"), title.range(of: "Level \(n)\\b", options: .regularExpression) != nil { break }
            Thread.sleep(forTimeInterval: 1)
        }
        Thread.sleep(forTimeInterval: 1)
        Review.closeIntroCards(app)
        Review.note("level \(n) starts (title: \(Review.el(app, "play.title").label))")
        Review.play(app, solution(n))
        guard var card = Review.waitForResult(app, consent: consent, in: self) else { return false }
        if card == "screen.paywall" {
            Thread.sleep(forTimeInterval: 1.5); UITestKit.shot("paywall-by-itself", in: self); Review.tap(app, "button.close"); Thread.sleep(forTimeInterval: 1)
            card = Review.waitForResult(app, in: self) ?? ""
        }
        guard card == "screen.win" else { Review.fact("level \(n): got \(card) instead of a win"); return false }
        Review.note("level \(n) won")
        Thread.sleep(forTimeInterval: 2)
        if next {
            Review.tap(app, "button.next"); Thread.sleep(forTimeInterval: 1)
            if Review.ids(app).contains("screen.paywall") { UITestKit.shot("paywall-by-itself", in: self); Review.tap(app, "button.close") }
            if Review.ids(app).contains("screen.gift") {
                Review.note("gift"); UITestKit.shot("gift-after-\(n)", in: self); Review.tap(app, "button.claim"); Thread.sleep(forTimeInterval: 1); Review.tap(app, "button.play")
            }
        }
        return true
    }

    /// 01 and 02: the live app (no -preview): real save, consent, Google test ads.
    func testFirstStartAndAds() {
        let app = XCUIApplication()
        Review.startRecording("01-first-start")
        app.launch(); Review.note("first start after install")
        _ = Review.el(app, "button.feed").waitForExistence(timeout: 25)
        Thread.sleep(forTimeInterval: 1.5)
        for n in 1...3 where !playLevel(app, n, next: n < 3, consent: n == 3) { break }
        Review.stopRecording()
        Review.startRecording("02-ads-levels-4-to-8")
        if Review.ids(app).contains("button.next") { Review.tap(app, "button.next") }
        for n in 4...8 {
            if !playLevel(app, n) {
                Review.note("stuck, restarting the app"); app.terminate(); app.launch(); Thread.sleep(forTimeInterval: 4); Review.tap(app, "button.play")
                if !playLevel(app, n) { break }
            }
        }
        Thread.sleep(forTimeInterval: 2)
        Review.stopRecording()
    }

    /// Checks the capture chain: one picture and one short recording.
    func testSmoke() {
        let app = UITestKit.launch(["-screen", "play", "-level", "52", "-nointro"])
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 20)
        Review.startRecording("smoke")
        Review.play(app, String(solution(51).prefix(3)))
        UITestKit.shot("smoke", in: self)
        Review.stopRecording()
    }

    func testNewRules() {
        Review.startRecording("03-new-rules")
        for (level, kind) in [(9, "gold"), (21, "ice"), (36, "mystery"), (51, "pair"), (101, "sleepy"), (151, "snail"), (201, "key")] {
            Review.note("level \(level): \(kind)")
            let app = UITestKit.launch(["-screen", "twist", "-kind", kind, "-level", "\(level)"])
            _ = Review.el(app, "button.gotit").waitForExistence(timeout: 15)
            Thread.sleep(forTimeInterval: 1.8)
            Review.closeIntroCards(app)
            Review.play(app, solution(level))
            let card = Review.waitForResult(app, limit: 25, in: self)
            Review.fact("rule level \(level) (\(kind)): \(card ?? "no result")")
            Thread.sleep(forTimeInterval: 1)
            app.terminate()
        }
        Review.stopRecording()
    }

    func testHardLevel() {
        Review.startRecording("04-hard-level")
        let app = UITestKit.launch(["-screen", "play", "-level", "240"])
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15)
        Review.closeIntroCards(app)
        Review.play(app, solution(240))
        Review.fact("level 240: \(Review.waitForResult(app, limit: 30, in: self) ?? "no result")")
        Thread.sleep(forTimeInterval: 3)
        Review.stopRecording()
    }

    func testFailAndRevive() {
        Review.startRecording("05-fail-and-revive")
        let app = UITestKit.launch(["-screen", "play", "-level", "30", "-nointro"])
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15)
        Review.play(app, ReviewSolutions.losing[30]!.first)
        Review.fact("fail 1: \(Review.waitForResult(app, limit: 25, in: self) ?? "none")")
        Thread.sleep(forTimeInterval: 1.5)
        Review.tap(app, "button.rescueAd"); Thread.sleep(forTimeInterval: 3)
        Review.waitSettled()
        UITestKit.shot("state-after-rescue", in: self)
        Review.play(app, ReviewSolutions.losing[30]!.second)
        Review.fact("fail 2: \(Review.waitForResult(app, limit: 25, in: self) ?? "none")")
        Thread.sleep(forTimeInterval: 1.5)
        Review.tap(app, "button.giveup"); Thread.sleep(forTimeInterval: 3)
        UITestKit.shot("state-lost-after-rescue", in: self)
        Review.tap(app, "button.retry"); Thread.sleep(forTimeInterval: 3)
        Review.stopRecording()
    }

    func testModes() {
        Review.startRecording("06-modes")
        var app = UITestKit.launch(["-screen", "daily"])
        Review.tap(app, "button.playDaily", wait: 15); Review.note("Daily Picture opens")
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 1.5)
        UITestKit.shot("state-daily-play", in: self)
        let day = Int((Date().timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT())) / 86400)
        Review.play(app, ReviewSolutions.daily[day] ?? "")
        Review.fact("daily \(day): \(Review.waitForResult(app, limit: 25, in: self) ?? "no result")")
        Thread.sleep(forTimeInterval: 2); UITestKit.shot("state-daily-result", in: self)
        Review.tap(app, "button.remindNo", wait: 1); Thread.sleep(forTimeInterval: 1); Review.tap(app, "button.next", wait: 2); Thread.sleep(forTimeInterval: 1.5)
        Review.tap(app, "button.daily"); Thread.sleep(forTimeInterval: 1.5); UITestKit.shot("state-daily-done", in: self)
        app.terminate()
        app = UITestKit.launch(["-screen", "rain"])
        Review.tap(app, "button.startRain", wait: 15); Review.note("Candy Rain starts")
        rain(app, maxTaps: 60)
        Thread.sleep(forTimeInterval: 1.5); UITestKit.shot("state-rain-rescue", in: self)
        if Review.tap(app, "button.rescueAd", wait: 2) { Review.note("keep going"); Thread.sleep(forTimeInterval: 3); rain(app, maxTaps: 60) }
        if Review.ids(app).contains("screen.rescue") {
            Review.tap(app, "button.giveup", wait: 2)
            _ = Review.el(app, "screen.rainover").waitForExistence(timeout: 15)
            Thread.sleep(forTimeInterval: 2); UITestKit.shot("state-rain-over-real", in: self)
        } else {
            Review.note("no card came: waiting 10 s to show that the run does not end"); Thread.sleep(forTimeInterval: 10)
            UITestKit.shot("state-rain-stuck", in: self)
            Review.fact("rain after the first picture: ids \(Review.ids(app).sorted().filter { $0.hasPrefix("screen") || $0.hasPrefix("lane") })")
            Review.tap(app, "button.pause"); Thread.sleep(forTimeInterval: 1); Review.tap(app, "button.leave"); Thread.sleep(forTimeInterval: 2)
        }
        Review.stopRecording()
    }

    private func rain(_ app: XCUIApplication, maxTaps: Int) {
        let points = Review.lanePoints(app)
        guard !points.isEmpty else { return }
        for i in 0..<maxTaps {
            Review.tap(app, at: points[i % points.count])
            Thread.sleep(forTimeInterval: 0.8)
            if i % 4 == 3 {
                let now = Review.ids(app)
                if now.contains("screen.rescue") || now.contains("screen.rainover") { Review.note("pond is full"); return }
            }
        }
    }

    func testAllMenus() {
        Review.startRecording("07-all-menus")
        let app = UITestKit.launch(["-screen", "home"])
        _ = Review.el(app, "screen.home").waitForExistence(timeout: 15)
        func go(_ id: String, _ seconds: Double = 1.1) { Review.tap(app, id, wait: 3); Thread.sleep(forTimeInterval: seconds) }
        go("button.gus"); go("button.coins"); go("tab.pond")
        go("button.settings")
        for id in ["toggle.sound", "toggle.music", "toggle.haptics", "toggle.bold", "toggle.calm"] { go(id, 0.6) }
        go("button.privacy", 2.5); go("button.restore", 1); Review.cancelAppleWindow(app, shot: "state-settings-restore", in: self)
        go("button.support", 3)
        Review.fact("after Support the app state is \(app.state.rawValue) (4 = in front)"); UITestKit.shot("state-menu-support", in: self); app.activate()
        go("button.terms", 3); UITestKit.shot("state-menu-terms", in: self); app.activate(); Thread.sleep(forTimeInterval: 1)
        go("button.close")
        go("button.daily"); go("button.close"); go("button.rain"); go("button.close"); go("button.noads", 1.8)
        go("plan.month"); go("plan.year"); go("button.subscribe", 1); Review.cancelAppleWindow(app, shot: "state-paywall-subscribe", in: self); go("button.restore", 1); Review.cancelAppleWindow(app, shot: "state-paywall-restore", in: self); go("button.close")
        go("tab.map"); app.swipeUp(); app.swipeDown(); Thread.sleep(forTimeInterval: 1)
        go("tab.gallery"); for w in [2, 6, 1] { go("gallery.world.\(w)", 0.8) }
        go("gallery.pic.1", 1.5); go("button.replay", 2.5); go("button.pause"); go("button.resume"); go("button.pause"); go("button.restart", 2); go("button.pause"); go("button.leave")
        go("tab.hats"); go("hat.flower.buy"); go("hat.party.try", 3)
        if Review.ids(app).contains("screen.play") { go("button.pause"); go("button.leave") }
        go("tab.hats"); go("hat.crown.pass", 1.8); go("button.close")
        go("tab.shop"); go("button.pass", 1.8); go("button.close"); go("shop.pack.1", 1); Review.cancelAppleWindow(app, shot: "state-shop-buy", in: self); app.swipeUp(); Thread.sleep(forTimeInterval: 0.6)
        go("shop.free", 3); go("shop.boosterbox", 1.5); go("shop.removeads", 1); Review.cancelAppleWindow(app, shot: "state-shop-removeads", in: self); go("tab.pond")
        Review.stopRecording()
    }

    /// Live save, so that force quit and reopen shows what is really kept.
    func testStress() {
        Review.startRecording("08-stress")
        let app = XCUIApplication()
        app.launch()
        Review.tap(app, "button.feed", wait: 25); Thread.sleep(forTimeInterval: 1)
        var points = Review.lanePoints(app)
        func spam(_ times: Int) { for i in 0..<times where !points.isEmpty { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: points[i % points.count].x, dy: points[i % points.count].y)).doubleTap() } }
        Review.note("double taps on every line"); spam(6)
        Review.note("home button mid-level"); XCUIDevice.shared.press(.home); Thread.sleep(forTimeInterval: 3)
        app.activate(); Thread.sleep(forTimeInterval: 2); UITestKit.shot("state-back-from-background", in: self)
        Review.tap(app, "button.resume", wait: 3)
        Review.note("finish the level"); spam(10)
        let first = Review.waitForResult(app, limit: 30, in: self)
        Review.fact("stress level 1: \(first ?? "no result")")
        if first == "screen.win" {
            Review.note("double tap on Next"); Review.el(app, "button.next").doubleTap(); Thread.sleep(forTimeInterval: 2)
            Review.fact("title after a double tap on Next: \(Review.el(app, "play.title").label)")
        }
        let coins = Review.el(app, "play.coins").label
        Review.note("force quit"); app.terminate(); Thread.sleep(forTimeInterval: 1); app.launch()
        Thread.sleep(forTimeInterval: 6); UITestKit.shot("state-after-force-quit", in: self)
        Review.fact("coins before force quit: \(coins); ids after reopening: \(Review.ids(app).sorted().filter { $0.hasPrefix("screen") || $0.hasPrefix("button") || $0.hasPrefix("play") })")
        Review.fact("coins after reopening: \(Review.el(app, "play.coins").exists ? Review.el(app, "play.coins").label : Review.el(app, "button.coins").label)")
        app.terminate()
        // Leaving in the middle of a move, on a bigger level.
        let big = UITestKit.launch(["-screen", "play", "-level", "60", "-nointro"])
        points = Review.lanePoints(big)
        for p in points { Review.tap(big, at: p) }
        Review.note("pause and leave while frogs are eating")
        Review.tap(big, "button.pause"); Review.tap(big, "button.leave"); Thread.sleep(forTimeInterval: 1.5)
        for tab in ["tab.map", "tab.shop", "tab.hats", "tab.gallery", "tab.pond"] { Review.tap(big, tab, wait: 2) }
        Review.tap(big, "button.play"); Thread.sleep(forTimeInterval: 2.5)
        Review.stopRecording()
    }

    /// Short clips of bugs found by reading the code. They show what happens; nothing is changed to provoke them.
    func testProofs() {
        Review.startRecording("proof-rescue-at-7-pads")
        var app = UITestKit.launch(["-screen", "play", "-level", "30", "-nointro", "-coins", "2480"])
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15)
        for _ in 0..<2 {
            Review.tap(app, "booster.pad"); Thread.sleep(forTimeInterval: 1)
            Review.tap(app, "button.coins", wait: 2); Thread.sleep(forTimeInterval: 1); Review.tap(app, "booster.pad"); Thread.sleep(forTimeInterval: 1)
        }
        func pads() -> Int { return Review.ids(app).filter { $0.hasPrefix("pad.") }.count }
        Review.fact("pads after two extra pads: \(pads())")
        Review.play(app, "22332233")
        Review.fact("7 pads: \(Review.waitForResult(app, limit: 25, in: self) ?? "none"), coins \(Review.el(app, "play.coins").label)")
        UITestKit.shot("proof-rescue-at-7-pads-offer", in: self)
        Review.tap(app, "button.rescueCoins"); Thread.sleep(forTimeInterval: 3)
        Review.fact("after paying: pads \(pads()), coins \(Review.el(app, "play.coins").label)")
        UITestKit.shot("proof-rescue-at-7-pads-paid", in: self)
        Review.stopRecording(); app.terminate()

        Review.startRecording("proof-booster-not-enough-coins")
        app = UITestKit.launch(["-screen", "play", "-level", "28", "-nointro", "-coins", "10"])
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15)
        Review.tap(app, "booster.pad"); Thread.sleep(forTimeInterval: 1.2)
        for _ in 0..<3 { Review.tap(app, "button.coins", wait: 2); Thread.sleep(forTimeInterval: 0.8) }
        Review.stopRecording(); app.terminate()

        Review.startRecording("proof-replay-arrow-blocks-line")
        app = UITestKit.launch(["-screen", "gallery", "-level", "5"])
        Review.tap(app, "gallery.pic.1", wait: 15); Review.tap(app, "button.replay"); Thread.sleep(forTimeInterval: 2.5)
        let points = Review.lanePoints(app)
        if points.count > 1 { for _ in 0..<3 { Review.tap(app, at: points[1]); Thread.sleep(forTimeInterval: 0.8) } }
        UITestKit.shot("proof-replay-arrow", in: self)
        Review.stopRecording(); app.terminate()
    }

    /// Ad log: levels 1-20 in a row, then level 2 again. The game's own ad rules run; the ad itself is the stand-in.
    func testAdLog() {
        let app = UITestKit.launch(["-skipSplash"])
        _ = Review.el(app, "button.feed").waitForExistence(timeout: 25)
        for n in 1...20 {
            let ok = playLevel(app, n)
            Review.fact("adlog level \(n) \(ok ? "won" : "NOT finished") at \(ISO8601DateFormatter().string(from: Date()))")
            if !ok { return }
        }
        if Review.ids(app).contains("screen.play") { Review.tap(app, "button.pause"); Review.tap(app, "button.leave") }
        Review.tap(app, "tab.gallery"); Review.tap(app, "gallery.pic.2"); Review.tap(app, "button.replay")
        Thread.sleep(forTimeInterval: 1.5)
        Review.fact("adlog REPLAY of level 2 starts at \(ISO8601DateFormatter().string(from: Date()))")
        Review.fact("adlog replay level 2: \(playLevel(app, 2, next: false))")
    }

    /// Ad log, second part: a player who has finished level 20 replays level 2.
    func testAdLogReplay() {
        let app = UITestKit.launch(["-screen", "gallery", "-level", "21"])
        Review.tap(app, "gallery.pic.2", wait: 20); Review.tap(app, "button.replay")
        Review.fact("adlog replay of level 2 after level 20: \(playLevel(app, 2, next: false) ? "won" : "NOT finished")")
    }

    /// The recorder script samples memory and CPU; frames are counted later from these recordings.
    func testPerformance() {
        for n in [1, 140, 300] {
            let app = UITestKit.launch(["-screen", "play", "-level", "\(n)", "-nointro"])
            _ = Review.el(app, "lane.0").waitForExistence(timeout: 15)
            Review.startRecording("perf-level-\(n)")
            Review.play(app, String(solution(n).prefix(10)))
            Review.stopRecording(); app.terminate()
        }
        let app = UITestKit.launch(["-screen", "rainplay"])
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15)
        let end = Date().addingTimeInterval(300)
        Review.fact("perf rain begins \(Int(Date().timeIntervalSince1970))")
        while Date() < end {
            rain(app, maxTaps: 40)
            if !Review.ids(app).contains("screen.rescue"), !Review.ids(app).contains("screen.rainover") {
                Review.tap(app, "button.pause", wait: 1); Review.tap(app, "button.restart", wait: 2); Thread.sleep(forTimeInterval: 2)
            }
            for id in ["button.rescueAd", "button.giveup", "button.retry"] where Review.el(app, id).exists { Review.tap(app, id); Thread.sleep(forTimeInterval: 2) }
        }
        Review.fact("perf rain ends \(Int(Date().timeIntervalSince1970))")
        Review.startRecording("perf-rain-after-5-min"); rain(app, maxTaps: 10); Review.stopRecording()
    }

    func testStartTime() {
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)]) { UITestKit.launch(["-screen", "home"]) }
    }
}
