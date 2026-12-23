import XCTest

/// R01 still pictures. Every method is independent, so CI can spread them over several Macs.
@MainActor
final class ReviewShots: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }

    private func open(_ args: [String], _ id: String?, _ name: String, settle: TimeInterval = 1.6) -> XCUIApplication {
        let app = UITestKit.launch(args)
        if !UITestKit.waitForScreen(app, id: id, timeout: 20) { Review.fact("\(name): \(id ?? "screen") not found, ids \(Review.ids(app).sorted().prefix(15))") }
        UITestKit.settle(settle)
        UITestKit.shot(name, in: self)
        return app
    }

    private func tour(_ part: ArraySlice<ScreenCase>) {
        for item in part {
            let app = open(item.args, item.expect, item.shot, settle: item.shot == "01_splash" ? 0.3 : 1.6)
            app.terminate()
        }
    }

    func testTourA() { tour(ScreenCatalog.all[0..<18]) }
    func testTourB() { tour(ScreenCatalog.all[18...]) }

    private func levels(_ numbers: [Int]) {
        for n in numbers {
            let name = String(format: "level-%03d", n)
            // First with the rule or booster card, as a player meets it, then the bare field.
            let app = UITestKit.launch(["-screen", "play", "-level", "\(n)"])
            _ = UITestKit.waitForScreen(app, id: "screen.play", timeout: 20)
            UITestKit.settle(1.6)
            Review.closeIntroCards(app, shot: name, in: self)
            UITestKit.settle(1)
            UITestKit.shot(name, in: self)
            app.terminate()
        }
    }

    func testLevelsA() { levels([1, 9, 10, 21, 36, 51, 60, 101]) }
    func testLevelsB() { levels([140, 151, 201, 240, 251, 290, 300]) }

    /// Small and large phones.
    func testKeyScreens() {
        let keys: [([String], String, String)] = [
            (["-screen", "home"], "screen.home", "06_home"),
            (["-screen", "map", "-level", "28"], "screen.map", "07_map"),
            (["-screen", "play", "-level", "1", "-nointro"], "screen.play", "level-001"),
            (["-screen", "play", "-level", "140", "-nointro"], "screen.play", "level-140"),
            (["-screen", "play", "-level", "300", "-nointro"], "screen.play", "level-300"),
            (["-screen", "win", "-level", "27", "-stars", "3"], "screen.win", "13_win"),
            (["-screen", "rescue", "-level", "30"], "screen.rescue", "14_rescue_offer"),
            (["-screen", "lost", "-level", "28"], "screen.lost", "15_lost"),
            (["-screen", "shop"], "screen.shop", "22_shop"),
            (["-screen", "paywall", "-plan", "year"], "screen.paywall", "23_no_ads_pass_year"),
            (["-screen", "settings"], "screen.settings", "25_settings"),
        ]
        for key in keys { open(key.0, key.1, key.2).terminate() }
    }

    /// Popups, empty, offline and error states, and states inside a level.
    func testStatesMenus() {
        var app = open(["-screen", "gallery", "-level", "1"], "screen.gallery", "state-gallery-empty")
        app.terminate()
        app = open(["-screen", "gallery", "-level", "120"], "screen.gallery", "state-gallery-120-done")
        if Review.tap(app, "gallery.pic.1") { UITestKit.settle(); UITestKit.shot("state-gallery-picture", in: self) }
        app.terminate()
        app = open(["-screen", "map", "-level", "1"], "screen.map", "state-map-first")
        app.terminate()
        app = open(["-screen", "map", "-level", "300"], "screen.map", "state-map-last")
        app.terminate()
        app = open(["-screen", "home", "-level", "300"], "screen.home", "state-home-level-300")
        app.terminate()
        app = open(["-screen", "hats", "-coins", "50"], "screen.hats", "state-hats-poor")
        if Review.tap(app, "hat.flower.buy") { UITestKit.settle(0.5); UITestKit.shot("state-hats-not-enough-coins", in: self) }
        app.terminate()
        app = open(["-screen", "hats", "-coins", "5000"], "screen.hats", "state-hats-rich")
        if Review.tap(app, "hat.party.buy") { UITestKit.settle(); UITestKit.shot("state-hats-bought", in: self) }
        app.terminate()
        app = open(["-screen", "shop"], "screen.shop", "state-shop-top")
        app.swipeUp(); UITestKit.settle(); UITestKit.shot("state-shop-bottom", in: self)
        if Review.tap(app, "shop.free") { UITestKit.settle(2.5); UITestKit.shot("state-shop-free-coins", in: self) }
        if Review.tap(app, "button.retry", wait: 2) { UITestKit.settle(0.3); UITestKit.shot("state-shop-retry", in: self) }
        app.terminate()
        app = open(["-screen", "paywall"], "screen.paywall", "state-paywall")
        if Review.tap(app, "button.restore") { UITestKit.settle(2); UITestKit.shot("state-paywall-restore", in: self) }
        app.terminate()
        app = open(["-screen", "settings"], "screen.settings", "state-settings")
        for id in ["toggle.bold", "toggle.calm"] { Review.tap(app, id) }
        UITestKit.settle(0.6); UITestKit.shot("state-settings-bold-calm", in: self)
        if Review.tap(app, "button.restore", wait: 2) { UITestKit.settle(2); UITestKit.shot("state-settings-restore", in: self) }
        app.terminate()
        for stars in 1...2 {
            app = open(["-screen", "win", "-level", "27", "-stars", "\(stars)"], "screen.win", "state-win-\(stars)-star")
            app.terminate()
        }
    }

    /// Again on a clean simulator: in the first run Apple's sign-in window covered these.
    func testStarsAndSettings() {
        for stars in 1...2 { open(["-screen", "win", "-level", "27", "-stars", "\(stars)"], "screen.win", "state-win-\(stars)-star").terminate() }
        open(["-screen", "settings"], "screen.settings", "state-settings").terminate()
    }

    func testStatesPlay() {
        // Tongues in the air: several frogs at work at once.
        var app = UITestKit.launch(["-screen", "play", "-level", "52", "-nointro"])
        var points = Review.lanePoints(app)
        UITestKit.settle(1)
        for p in points.prefix(4) { Review.tap(app, at: p) }
        for i in 1...4 { UITestKit.shot("state-tongues-\(i)", in: self); UITestKit.settle(0.15) }
        app.terminate()
        // Bold candies, calm motion and a hat on the pads.
        app = UITestKit.launch(["-screen", "hats", "-coins", "9000", "-level", "52"])
        Review.tap(app, "hat.party.buy", wait: 15); UITestKit.settle(0.5)
        Review.tap(app, "hat.party.wear", wait: 1)
        Review.tap(app, "tab.pond"); Review.tap(app, "button.settings"); Review.tap(app, "toggle.bold"); Review.tap(app, "toggle.calm")
        Review.tap(app, "button.close"); UITestKit.settle(0.5); Review.tap(app, "button.play"); UITestKit.settle(2.5)
        Review.closeIntroCards(app)
        points = Review.lanePoints(app)
        for p in points.prefix(3) { Review.tap(app, at: p) }
        UITestKit.shot("state-bold-candy-hat", in: self)
        app.terminate()
        // Boosters inside a level.
        for kind in ["hint", "pad", "shuffle", "lick"] {
            app = UITestKit.launch(["-screen", "play", "-level", "28", "-nointro", "-coins", "2480"])
            points = Review.lanePoints(app)
            if kind == "lick", let p = points.first { Review.tap(app, at: p); Review.waitSettled() }
            Review.tap(app, "booster.\(kind)"); UITestKit.settle()
            UITestKit.shot("state-booster-\(kind)-offer", in: self)
            if Review.tap(app, "button.coins", wait: 2) { UITestKit.settle(1.2); UITestKit.shot("state-booster-\(kind)-bought", in: self) }
            Review.tap(app, "booster.\(kind)", wait: 2); UITestKit.settle(1)
            UITestKit.shot("state-booster-\(kind)-used", in: self)
            app.terminate()
        }
        // Too few coins for a booster.
        app = UITestKit.launch(["-screen", "play", "-level", "28", "-nointro", "-coins", "10"])
        _ = Review.lanePoints(app)
        Review.tap(app, "booster.pad"); UITestKit.settle(); Review.tap(app, "button.coins", wait: 2)
        UITestKit.settle(0.4); UITestKit.shot("state-booster-not-enough-coins", in: self)
        app.terminate()
        // All pads full, then the real rescue and lost cards.
        app = UITestKit.launch(["-screen", "play", "-level", "30", "-nointro"])
        Review.play(app, ReviewSolutions.losing[30]!.first) { step in
            if step == 5 { UITestKit.settle(1.2); UITestKit.shot("state-all-pads-full", in: self) }
        }
        _ = Review.el(app, "screen.rescue").waitForExistence(timeout: 12)
        UITestKit.settle(); UITestKit.shot("state-rescue-real", in: self)
        if Review.tap(app, "button.giveup") { UITestKit.settle(3); UITestKit.shot("state-lost-real", in: self) }
        app.terminate()
        // Blocked taps: a locked line and a sleeping frog.
        for (level, name) in [(201, "locked"), (101, "sleepy")] {
            app = UITestKit.launch(["-screen", "play", "-level", "\(level)", "-nointro"])
            points = Review.lanePoints(app)
            for (i, p) in points.enumerated() { Review.tap(app, at: p); UITestKit.shot("state-blocked-\(name)-line\(i)", in: self) }
            app.terminate()
        }
    }
}
