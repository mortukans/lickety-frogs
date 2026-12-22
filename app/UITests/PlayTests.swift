import XCTest

/// (2) Plays level 1 to the end by tapping lanes. (3) M2 levels 1, 52, 110, 201, 300 on every size.
@MainActor
final class PlayTests: XCTestCase {
    /// Level 1 solution from levels.json ("001111"): left line twice, then the right line four times.
    static let level1Solution = [0, 0, 1, 1, 1, 1]

    func testM2Levels() {
        continueAfterFailure = true
        for level in ScreenCatalog.m2Levels {
            XCTContext.runActivity(named: "level \(level)") { _ in
                let app = UITestKit.launch(["-screen", "play", "-level", "\(level)", "-nointro"])
                let found = UITestKit.waitForScreen(app, id: "screen.play", timeout: 8)
                UITestKit.settle(1.8)   // intro drop of the picture
                let name = String(format: "m2_level_%03d", level)
                UITestKit.shot(name, in: self)
                UITestKit.assertFieldIsDrawn(name)
                XCTAssertTrue(found, "QA \(name): screen.play not found")
                UITestKit.assertLayout(app, name: name, in: self)
                app.terminate()
            }
        }
    }

    func testPlayLevel1ToTheEnd() {
        continueAfterFailure = true
        let app = UITestKit.launch(["-screen", "play", "-level", "1", "-nointro"])
        XCTAssertTrue(UITestKit.waitForScreen(app, id: "screen.play", timeout: 8), "QA level 1: screen.play not found")
        UITestKit.settle(1.8)
        UITestKit.shot("l1_00_start", in: self)
        UITestKit.assertFieldIsDrawn("l1_00_start")
        XCTAssertTrue(Self.playLevel1(app, in: self), "QA level 1: no win/result after the stored solution")
        UITestKit.settle(1.0)
        UITestKit.shot("l1_99_end", in: self)
        UITestKit.assertLayout(app, name: "l1_99_end", in: self)
    }

    /// Taps the stored solution, then keeps tapping both lines for a while in case the board was still busy.
    /// Returns true when a win/result element appears.
    static func playLevel1(_ app: XCUIApplication, in test: XCTestCase) -> Bool {
        let win = UITestKit.winElement(app)
        for (step, line) in level1Solution.enumerated() {
            UITestKit.tapLane(line, lanes: 2, app: app)
            UITestKit.settle(step == 0 ? 2.5 : 3.0)   // a frog licks up to 18 candies: let it finish
            if step == 2 { UITestKit.shot("l1_03_middle", in: test) }
            if win.exists { return true }
        }
        if win.waitForExistence(timeout: 12) { return true }
        for attempt in 0..<8 {
            UITestKit.tapLane(attempt % 2, lanes: 2, app: app)
            if win.waitForExistence(timeout: 3) { return true }
        }
        return false
    }
}
