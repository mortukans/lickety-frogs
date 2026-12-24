import XCTest

/// Round R04: the owner's phone stuttered while the frogs eat. Fast taps, no waiting, no snapshots while it counts.
@MainActor
final class R04: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }
    override func tearDown() async throws { Review.stopRecording() }

    private func hammer(_ app: XCUIApplication, seconds: TimeInterval) {
        let points = Review.lanePoints(app)
        guard !points.isEmpty else { return XCTFail("no lines") }
        let end = Date().addingTimeInterval(seconds)
        var turn = 0
        while Date() < end { Review.tap(app, at: points[turn % points.count]); turn += 1 }
        Review.fact("taps: \(turn) in \(Int(seconds)) s")
    }

    /// The numbers are in logs/app.log, lines with PROBE.
    func testLag() {
        for args in [["-screen", "play", "-level", "13"], ["-screen", "play", "-level", "12"], ["-screen", "play", "-level", "140"],
                     ["-screen", "rainplay"]] {
            for _ in 0..<2 {
                let app = UITestKit.launch(args + ["-nointro", "-frameProbe"])
                _ = Review.el(app, "lane.0").waitForExistence(timeout: 20)
                Thread.sleep(forTimeInterval: 1.5)
                hammer(app, seconds: 16)
                app.terminate()
            }
        }
    }

    /// The game taps itself: only the app's own work is counted. mac-tests.sh takes stack samples meanwhile.
    func testSelf() {
        for args in [["-screen", "play", "-level", "13"], ["-screen", "play", "-level", "140"], ["-screen", "rainplay"]] {
            let app = UITestKit.launch(args + ["-nointro", "-frameProbe", "-autoTap"])
            Thread.sleep(forTimeInterval: 16)
            app.terminate()
        }
    }

    /// Is there sound, also after a trip to the background? The answer is in logs/app.log, lines with SOUND.
    func testSound() {
        let app = UITestKit.launch(["-screen", "play", "-level", "13", "-nointro", "-soundProbe", "-autoTap"])
        Thread.sleep(forTimeInterval: 6)
        XCUIDevice.shared.press(.home); Thread.sleep(forTimeInterval: 4); app.activate(); Thread.sleep(forTimeInterval: 2)
        Review.tap(app, "button.resume"); Thread.sleep(forTimeInterval: 7)
        UITestKit.shot("sound-after-return", in: self)
        app.terminate()
    }

    /// Film and pictures of tongues, numbers and combo words, to compare the look.
    func testLook() {
        Review.startRecording("look")
        for args in [["-screen", "play", "-level", "13"], ["-screen", "play", "-level", "140"], ["-screen", "rainplay"]] {
            let app = UITestKit.launch(args + ["-nointro"])
            let points = Review.lanePoints(app)
            Thread.sleep(forTimeInterval: 1)
            UITestKit.shot("look-\(args.last ?? "")-start", in: self)
            for turn in 0..<14 {
                Review.tap(app, at: points[turn % points.count])
                if turn > 2 { UITestKit.shot("look-\(args.last ?? "")-\(turn)", in: self) }
            }
            app.terminate()
        }
        Review.stopRecording()
    }
}
