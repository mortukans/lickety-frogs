import XCTest

/// Play agent: screenshots of the play field (M2 levels) and level 1 played to the end by tapping lanes.
/// Works with the kit shell (taps "Level 1" on home, `-boardLevel N` picks the level) and with the screens shell
/// (`-screen play -level N`). qa owns this folder; move or merge freely.
final class PlayFieldShotsTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    private func openBoard(level: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-preview", "-uitest", "-nointro", "-skipSplash", "-boardLevel", "\(level)",
                               "-screen", "play", "-level", "\(level)"]
        app.launch()
        let board = app.descendants(matching: .any)["play.board"].firstMatch
        if !board.waitForExistence(timeout: 6) {
            let play = app.buttons["button.play"].firstMatch
            if play.exists {
                play.tap()
            } else {
                // Kit shell: the "Level 1" button on home. Tap it by coordinate (the glossy style hides the button trait).
                let level1 = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Level'")).firstMatch
                if level1.waitForExistence(timeout: 8) {
                    Thread.sleep(forTimeInterval: 0.8)
                    level1.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                }
            }
            _ = board.waitForExistence(timeout: 8)
        }
        return app
    }

    @MainActor
    func testPlayFieldLevels() {
        for level in [1, 52, 110, 201, 300] {
            let app = openBoard(level: level)
            Thread.sleep(forTimeInterval: 2.2)   // the picture drops in
            Screenshot.take(String(format: "play_level_%03d", level), in: self)
            app.terminate()
        }
    }

    @MainActor
    func testLevel1ToTheEnd() {
        let app = openBoard(level: 1)
        Thread.sleep(forTimeInterval: 1.5)
        Screenshot.take("play1_00_start", in: self)
        for (step, line) in [0, 0, 1, 1, 1, 1].enumerated() {
            let lane = app.descendants(matching: .any)["lane.\(line)"].firstMatch
            XCTAssertTrue(lane.waitForExistence(timeout: 3), "lane.\(line) missing")
            lane.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
            Thread.sleep(forTimeInterval: step == 0 ? 0.5 : 2.6)
            if step == 0 { Screenshot.take("play1_01_tongue", in: self) }
            if step == 2 { Screenshot.take("play1_03_middle", in: self) }
        }
        let won = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier IN %@ OR label CONTAINS 'Well done'", ["screen.win", "screen.result", "button.next"])).firstMatch
        XCTAssertTrue(won.waitForExistence(timeout: 15), "level 1: no win after the stored solution")
        Thread.sleep(forTimeInterval: 0.6)
        Screenshot.take("play1_99_end", in: self)
    }
}
