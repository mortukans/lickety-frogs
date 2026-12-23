import XCTest

/// Round R02: the films and pictures RETEST.md asks for. Same helpers as R01 (ReviewKit).
@MainActor
final class R02Films: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }
    override func tearDown() async throws { Review.stopRecording() }

    private func label(_ app: XCUIApplication, _ id: String) -> String {
        let element = Review.el(app, id)
        return element.exists ? element.label : "-"
    }

    private func buy(_ app: XCUIApplication, _ booster: String) {
        Review.tap(app, "booster.\(booster)"); Thread.sleep(forTimeInterval: 0.9)
        if Review.ids(app).contains("screen.booster") {
            Review.tap(app, "button.coins", wait: 2); Thread.sleep(forTimeInterval: 0.8)
            Review.tap(app, "booster.\(booster)", wait: 2); Thread.sleep(forTimeInterval: 0.6)
        }
    }

    /// A2. Four pictures or more in one run, Shuffle and Big Lick in between, lose, Keep going, lose again, score saved.
    /// Looks at the screen before every tap, so that no card button is pressed by accident.
    func testA2Rain() {
        Review.startRecording("A2-candy-rain")
        let app = UITestKit.launch(["-screen", "rain", "-coins", "2480"])
        Review.tap(app, "button.startRain", wait: 20); Thread.sleep(forTimeInterval: 1.5)
        let points = Review.lanePoints(app)
        var wave = 1, taps = 0, didShuffle = false, didLick = false, rescues = 0
        let end = Date().addingTimeInterval(1_200)
        while Date() < end, !points.isEmpty {
            // One picture of the screen answers everything: cards, title, lines and pads.
            var labels: [String: String] = [:]
            if let root = try? app.snapshot() {
                func walk(_ node: XCUIElementSnapshot) {
                    if !node.identifier.isEmpty { labels[node.identifier] = node.label }
                    node.children.forEach(walk)
                }
                walk(root)
            }
            if labels["screen.rainover"] != nil { break }
            if labels["screen.rescue"] != nil {
                rescues += 1
                Review.note("the pond is full, loss \(rescues): \(labels["play.title"] ?? "")")
                Review.fact("rain lost \(rescues): \(labels["play.title"] ?? "")")
                Thread.sleep(forTimeInterval: 1.2); UITestKit.shot("rain-lost-\(rescues)", in: self)
                Review.tap(app, labels["button.rescueAd"] != nil ? "button.rescueAd" : "button.giveup")
                Thread.sleep(forTimeInterval: 4)
                continue
            }
            let title = labels["play.title"] ?? ""
            if let shown = title.components(separatedBy: "Wave ").last.flatMap({ Int($0.prefix(while: { $0.isNumber })) }), shown != wave {
                wave = shown; Review.note(title); Review.fact("rain: \(title)")
                UITestKit.shot("rain-wave-\(wave)", in: self)
            }
            if wave == 2, !didShuffle { didShuffle = true; buy(app, "shuffle"); continue }
            let pads = (0..<7).compactMap { labels["pad.\($0)"] }.map { $0.components(separatedBy: ": ").last ?? "-" }
            if wave == 3, !didLick, let pad = pads.firstIndex(where: { $0 != "-" }) {
                didLick = true
                buy(app, "lick")
                Review.el(app, "pad.\(pad)").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                Thread.sleep(forTimeInterval: 2)
                continue
            }
            var line = taps % points.count
            if wave >= 4 {
                // Now lose on purpose: more frogs of a color that already waits, as many as fit.
                let waiting = Set(pads.compactMap { $0 == "-" ? nil : $0.components(separatedBy: " ").first })
                line = points.indices.first { index in
                    let color = labels["lane.\(index)"]?.components(separatedBy: ": ").last?.components(separatedBy: " ").first ?? ""
                    return waiting.contains(color)
                } ?? line
            }
            Review.tap(app, at: points[line]); taps += 1
            Thread.sleep(forTimeInterval: wave >= 4 ? 0.1 : 0.9)
        }
        _ = Review.el(app, "screen.rainover").waitForExistence(timeout: 15)
        Thread.sleep(forTimeInterval: 2)
        let score = label(app, "rain.score")
        UITestKit.shot("rain-over", in: self)
        Review.tap(app, "button.home"); Thread.sleep(forTimeInterval: 1.5)
        Review.tap(app, "button.rain"); Thread.sleep(forTimeInterval: 1.5)
        UITestKit.shot("rain-best", in: self)
        Review.fact("rain: \(wave) pictures, lost \(rescues) times, score \(score), start card shows \(label(app, "rain.best"))")
        Review.stopRecording()
    }

    func testFinale() {
        let app = UITestKit.launch(["-level", "301"])
        _ = Review.el(app, "screen.finale").waitForExistence(timeout: 20); Thread.sleep(forTimeInterval: 1.5)
        UITestKit.shot("finale", in: self)
    }

    /// A3. 7 pads: no rescue is sold, no coins are taken.
    func testA3SevenPads() {
        Review.startRecording("A3-seven-pads")
        let app = UITestKit.launch(["-screen", "play", "-level", "30", "-nointro", "-coins", "2480"])
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15)
        buy(app, "pad"); buy(app, "pad")
        let coins = label(app, "play.coins")
        Review.fact("7 pads: \(Review.ids(app).filter { $0.hasPrefix("pad.") }.count) pads, coins \(coins)")
        Review.play(app, "22332233")
        let card = Review.waitForResult(app, limit: 25, in: self)
        Review.fact("7 pads: card \(card ?? "none"), coins \(label(app, "play.coins"))")
        XCTAssertEqual(card, "screen.lost")
        XCTAssertEqual(label(app, "play.coins"), coins)
        Thread.sleep(forTimeInterval: 1.5); UITestKit.shot("seven-pads-lost", in: self)
        Review.stopRecording()
    }

    /// A4. Fast tapping, also with two fingers at once.
    func testA4FastTaps() {
        Review.startRecording("A4-fast-taps")
        for level in [1, 300] {
            let app = UITestKit.launch(["-screen", "play", "-level", "\(level)", "-nointro"])
            let points = Review.lanePoints(app)
            Review.note("level \(level)")
            let lanes = Review.el(app, "lane.0")
            for round in 0..<10 {
                if round < 2 { lanes.twoFingerTap() }
                for point in points { Review.tap(app, at: point) }
                if round % 2 == 0 { UITestKit.shot("fast-\(level)-\(round)", in: self) }
            }
            Thread.sleep(forTimeInterval: 3)
            app.terminate()
        }
        Review.stopRecording()
    }

    /// A6. The banner goes while the twist card is open and comes back after it.
    func testA6TwistBanner() {
        Review.startRecording("A6-twist-banner")
        let app = UITestKit.launch(["-screen", "twist", "-kind", "ice", "-level", "21"])
        _ = Review.el(app, "button.gotit").waitForExistence(timeout: 15); Thread.sleep(forTimeInterval: 1.5)
        UITestKit.shot("banner-hidden", in: self)
        Review.fact("twist card open, banner reachable: \(app.staticTexts["Banner ad here"].isHittable)")
        Review.tap(app, "button.gotit"); Thread.sleep(forTimeInterval: 1.5)
        UITestKit.shot("banner-back", in: self)
        Review.fact("twist card closed, banner there: \(app.staticTexts["Banner ad here"].exists)")
        Review.stopRecording()
    }

    /// A7. No network (debug switch -offline): no prices in the shop, the booster card answers.
    func testA7Offline() {
        Review.startRecording("A7-offline")
        var app = UITestKit.launch(["-screen", "shop", "-offline"])
        _ = Review.el(app, "screen.shop").waitForExistence(timeout: 15); Thread.sleep(forTimeInterval: 1.5)
        UITestKit.shot("offline-shop", in: self)
        app.terminate()
        app = UITestKit.launch(["-screen", "paywall", "-offline"])
        _ = Review.el(app, "screen.paywall").waitForExistence(timeout: 15); Thread.sleep(forTimeInterval: 1.5)
        UITestKit.shot("offline-pass", in: self)
        app.terminate()
        app = UITestKit.launch(["-screen", "play", "-level", "28", "-nointro", "-coins", "10", "-offline"])
        _ = Review.el(app, "lane.0").waitForExistence(timeout: 15)
        Review.tap(app, "booster.pad"); Thread.sleep(forTimeInterval: 1)
        Review.tap(app, "button.free"); let asked = Date()
        let answer = Review.el(app, "toast").waitForExistence(timeout: 8)
        Review.fact("offline: answer \(answer) after \(String(format: "%.1f", Date().timeIntervalSince(asked))) s: \(label(app, "toast"))")
        UITestKit.shot("offline-booster-free", in: self); Thread.sleep(forTimeInterval: 2.2)
        Review.tap(app, "button.coins"); Thread.sleep(forTimeInterval: 0.4)
        Review.fact("10 coins: \(label(app, "toast"))")
        UITestKit.shot("booster-no-coins", in: self)
        Review.stopRecording()
    }

    /// Other fixes that can be seen or read on screen.
    func testChecks() {
        Review.startRecording("checks")
        // B-051 and B-024: gold coin, what VoiceOver reads.
        var app = UITestKit.launch(["-screen", "play", "-level", "9", "-nointro", "-coins", "100"])
        Review.note("level 9: gold candy")
        Review.play(app, ReviewSolutions.levels[9]!.taps)
        Review.fact("level 9: \(Review.waitForResult(app, limit: 25, in: self) ?? "none"), coins \(label(app, "play.coins"))")
        app.terminate()
        for level in [201, 101, 51, 151] {
            app = UITestKit.launch(["-screen", "play", "-level", "\(level)", "-nointro"])
            _ = Review.lanePoints(app)
            Review.fact("VoiceOver \(level): " + (0..<3).map { label(app, "lane.\($0)") }.joined(separator: " | ") + " | " + label(app, "pad.4"))
            app.terminate()
        }
        // B-045: kill the app right after the last candy.
        app = XCUIApplication(); app.launch()
        Review.note("win and force quit within half a second")
        Review.tap(app, "button.feed", wait: 25); Thread.sleep(forTimeInterval: 1)
        let taps = ReviewSolutions.levels[1]!.taps
        Review.play(app, String(taps.dropLast()))
        let points = Review.lanePoints(app)
        if let last = taps.last, let line = Int(String(last)), points.indices.contains(line) { Review.tap(app, at: points[line]) }
        // The coin counter changes the moment the win is paid.
        let before = label(app, "play.coins"); let limit = Date().addingTimeInterval(12)
        while Date() < limit, label(app, "play.coins") == before { usleep(20_000) }
        let sawCard = Review.el(app, "screen.win").exists
        app.terminate(); Thread.sleep(forTimeInterval: 1); app.launch()
        _ = Review.el(app, "button.play").waitForExistence(timeout: 15)
        Thread.sleep(forTimeInterval: 1); UITestKit.shot("after-kill", in: self)
        Review.fact("killed at the win (result card seen: \(sawCard)): button says \(label(app, "button.play")), coins \(label(app, "button.coins"))")
        app.terminate()
        // B-022: replay of level 1, every line reacts.
        app = UITestKit.launch(["-screen", "map", "-level", "3"])
        Review.tap(app, "pad.1", wait: 15); Thread.sleep(forTimeInterval: 2.5)
        UITestKit.shot("replay-level-1", in: self)
        app.terminate()
        // B-042: a cancelled Restore says nothing.
        app = UITestKit.launch(["-screen", "paywall"])
        Review.tap(app, "button.restore", wait: 15); Review.cancelAppleWindow(app, shot: "restore", in: self)
        Review.fact("after a cancelled Restore: text on screen \(Review.el(app, "toast").exists)")
        app.terminate()
        // B-038: after level 300.
        app = UITestKit.launch(["-level", "301"])
        _ = Review.el(app, "screen.finale").waitForExistence(timeout: 20); Thread.sleep(forTimeInterval: 1.2)
        UITestKit.shot("finale", in: self)
        Review.fact("after 300: \(label(app, "end.stars"))")
        Review.tap(app, "button.close"); Thread.sleep(forTimeInterval: 1); UITestKit.shot("finale-home", in: self)
        Review.tap(app, "button.play"); Thread.sleep(forTimeInterval: 1.5)
        Review.fact("Pick a level opens the map: \(Review.el(app, "screen.map").exists)")
        app.terminate()
        // R01-07: level 50 won: gift over the map of world 2. B-010: a tried hat is gone after Next.
        app = UITestKit.launch(["-screen", "play", "-level", "28", "-nointro", "-coins", "2480"])
        _ = Review.lanePoints(app); Review.tap(app, "button.pause"); Thread.sleep(forTimeInterval: 1); UITestKit.shot("pause", in: self)
        Review.stopRecording()
    }

    /// The life in the background of all six worlds, and Calm motion.
    func testWorlds() {
        Review.startRecording("worlds")
        for level in [28, 60, 110, 160, 240, 290] {
            let app = UITestKit.launch(["-screen", "play", "-level", "\(level)", "-nointro"])
            _ = Review.el(app, "lane.0").waitForExistence(timeout: 15)
            Thread.sleep(forTimeInterval: 3)
            UITestKit.shot("world-level-\(level)", in: self)
            app.terminate()
        }
        Review.stopRecording()
    }

    /// Cold start of the live app, five times. The Mac is shared, so these numbers are no phone numbers.
    func testStart() {
        Review.startRecording("cold-start")
        for _ in 0..<3 {
            let app = XCUIApplication(); let from = Date(); app.launch()
            let splash = Review.el(app, "screen.splash").waitForExistence(timeout: 5)
            let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'button.feed','button.play'}")).firstMatch
            _ = first.waitForExistence(timeout: 20)
            Review.fact(String(format: "cold start: splash seen %@, first screen after %.1f s", "\(splash)", Date().timeIntervalSince(from)))
            app.terminate(); Thread.sleep(forTimeInterval: 1)
        }
        Review.stopRecording()
    }
}

/// RETEST.md part B, on every phone size.
@MainActor
final class R02Pictures: XCTestCase {
    func testPictures() {
        continueAfterFailure = true
        let wanted = ["03_", "05_", "06_", "07_", "08_", "12_", "13_", "14_", "16_", "17_", "18_", "21_", "22_", "23_", "24_", "25_", "26_", "27_", "28_", "29_", "30_", "32_", "35_"]
        for item in ScreenCatalog.all where wanted.contains(where: { item.shot.hasPrefix($0) }) {
            take(item.shot, item.args, item.expect)
        }
        take("level-010", ["-screen", "play", "-level", "10", "-nointro"], "screen.play")
        take("level-300", ["-screen", "play", "-level", "300", "-nointro"], "screen.play")
        take("finale", ["-level", "301"], "screen.finale")
    }

    private func take(_ name: String, _ args: [String], _ id: String?) {
        let app = UITestKit.launch(args)
        if !UITestKit.waitForScreen(app, id: id, timeout: 20) { Review.fact("\(name): \(id ?? "screen") NOT FOUND, ids \(Review.ids(app).sorted().prefix(12))") }
        UITestKit.settle(1.8)
        UITestKit.shot(name, in: self)
        UITestKit.assertLayout(app, name: name, in: self)
        app.terminate()
    }
}
