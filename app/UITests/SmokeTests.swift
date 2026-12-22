import XCTest

/// Starts the app with `-preview` (mock ads, no consent windows, throw-away save) and takes one screenshot.
/// The qa agent owns this folder; replace or extend freely.
final class SmokeTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchesAndTakesScreenshot() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-preview"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        // Splash takes about 1.2 s; give the first screen time to settle.
        Thread.sleep(forTimeInterval: 3)
        Screenshot.take("smoke_launch", in: self)
    }
}

/// Screenshot helper: always an XCTAttachment (kept in the .xcresult), and a PNG file when CI gives a folder.
/// CI runs `TEST_RUNNER_SCREENSHOT_DIR=<dir> xcodebuild test ...`; xcodebuild passes TEST_RUNNER_* variables to the
/// test runner with the prefix removed, so inside the test it is `SCREENSHOT_DIR`. Both names are read.
enum Screenshot {
    @MainActor
    static func take(_ name: String, in testCase: XCTestCase) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        testCase.add(attachment)

        let env = ProcessInfo.processInfo.environment
        guard let dir = env["SCREENSHOT_DIR"] ?? env["TEST_RUNNER_SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }
}
