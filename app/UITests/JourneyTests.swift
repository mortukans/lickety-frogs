import XCTest

/// (4) Home → Play → level 1 to the end → win/result → back to Home. Tabs on the way.
@MainActor
final class JourneyTests: XCTestCase {
    func testHomeLevelWinBack() throws {
        continueAfterFailure = false
        // Skip the splash and the tutorial: a returning player on level 1.
        let app = UITestKit.launch(["-screen", "home", "-level", "1"])
        let home = app.descendants(matching: .any)["screen.home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10), "QA journey: screen.home not found")
        UITestKit.settle(1.0)
        UITestKit.shot("journey_01_home", in: self)

        // Tabs: every tab opens its screen and comes back.
        continueAfterFailure = true
        for (tab, screen) in [("tab.map", "screen.map"), ("tab.gallery", "screen.gallery"),
                              ("tab.hats", "screen.hats"), ("tab.shop", "screen.shop"), ("tab.pond", "screen.home")] {
            let button = app.descendants(matching: .any)[tab].firstMatch
            guard button.waitForExistence(timeout: 3) else {
                XCTFail("QA journey: \(tab) not found"); continue
            }
            button.tap()
            let ok = app.descendants(matching: .any)[screen].firstMatch.waitForExistence(timeout: 5)
            UITestKit.settle(0.8)
            UITestKit.shot("journey_tab_\(tab.dropFirst(4))", in: self)
            XCTAssertTrue(ok, "QA journey: \(tab) did not open \(screen)")
        }
        continueAfterFailure = false

        let play = app.descendants(matching: .any)["button.play"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 5), "QA journey: button.play not found on Home")
        play.tap()
        XCTAssertTrue(app.descendants(matching: .any)["screen.play"].firstMatch.waitForExistence(timeout: 8),
                      "QA journey: Play did not open screen.play")
        // A twist/tutorial card may sit on top of level 1: close it if there is one.
        for id in ["button.feed", "button.gotit", "button.close"] {
            let card = app.descendants(matching: .any)[id].firstMatch
            if card.exists { card.tap() }
        }
        UITestKit.settle(1.8)
        UITestKit.shot("journey_02_level", in: self)

        let won = PlayTests.playLevel1(app, in: self)
        UITestKit.settle(1.5)
        UITestKit.shot("journey_03_result", in: self)
        XCTAssertTrue(won, "QA journey: no win/result screen after level 1")

        // Back home: Home button, or Next and then leave via pause.
        let homeButton = app.descendants(matching: .any)["button.home"].firstMatch
        if homeButton.waitForExistence(timeout: 3) {
            homeButton.tap()
        } else {
            let next = app.descendants(matching: .any)["button.next"].firstMatch
            XCTAssertTrue(next.waitForExistence(timeout: 5), "QA journey: neither button.home nor button.next on result")
            next.tap()
            // Level 2 opens: pause and leave.
            let pause = app.descendants(matching: .any)["button.pause"].firstMatch
            XCTAssertTrue(pause.waitForExistence(timeout: 8), "QA journey: button.pause not found in level 2")
            UITestKit.settle(1.5)
            UITestKit.shot("journey_04_level2", in: self)
            pause.tap()
            let leave = app.descendants(matching: .any)["button.leave"].firstMatch
            XCTAssertTrue(leave.waitForExistence(timeout: 4), "QA journey: button.leave not found on pause card")
            UITestKit.shot("journey_05_pause", in: self)
            leave.tap()
        }
        XCTAssertTrue(home.waitForExistence(timeout: 8), "QA journey: did not come back to screen.home")
        UITestKit.settle(1.0)
        UITestKit.shot("journey_06_home_again", in: self)
        UITestKit.assertLayout(app, name: "journey_06_home_again", in: self)
    }
}
