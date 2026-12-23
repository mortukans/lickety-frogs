import XCTest

/// Shared helpers for the Lickety Frogs UI tests (owner: qa).
/// Launch arguments follow docs/LAUNCH-ARGS.md: `-preview`, `-screen <name>`, `-level N` and friends.
@MainActor
enum UITestKit {
    /// The folder the CI step passes in. xcodebuild strips the `TEST_RUNNER_` prefix before the runner sees it,
    /// so both spellings are checked.
    static var screenshotDir: URL? {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["SCREENSHOT_DIR"] ?? env["TEST_RUNNER_SCREENSHOT_DIR"], !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Starts a fresh app with `-preview` (fake ads, no consent, throw-away save) plus `extra`.
    @discardableResult
    static func launch(_ extra: [String] = [], file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-preview", "-uitest"] + extra
        app.launchEnvironment["UITEST"] = "1"
        app.launch()
        return app
    }

    /// Saves a named screenshot as an XCTAttachment and, when the CI folder is set, as `<name>.png`.
    static func shot(_ name: String, in test: XCTestCase) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        test.add(attachment)
        if let dir = screenshotDir {
            let url = dir.appendingPathComponent(name + ".png")
            do { try screenshot.pngRepresentation.write(to: url) } catch {
                print("QA: could not write \(url.path): \(error)")
            }
        }
    }

    /// Waits until any element with an identifier starting with `screen.` exists (or the given one).
    @discardableResult
    static func waitForScreen(_ app: XCUIApplication, id: String?, timeout: TimeInterval = 8) -> Bool {
        if let id = id {
            return app.descendants(matching: .any)[id].firstMatch.waitForExistence(timeout: timeout)
        }
        let any = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'screen.'")).firstMatch
        return any.waitForExistence(timeout: timeout)
    }

    /// Lets springs, intros and count-ups finish before a picture is taken.
    static func settle(_ seconds: TimeInterval = 1.2) {
        Thread.sleep(forTimeInterval: seconds)
    }

    // MARK: Layout check

    struct LayoutProblem: CustomStringConvertible {
        let id: String
        let frame: CGRect
        let what: String
        var description: String { return "\(id) \(what) frame=\(String(describing: frame))" }
    }

    /// Every element with an accessibility identifier must be fully inside the window, and nothing tappable
    /// (button/tab/lane/pad/booster) may reach into the home-bar strip. Elements inside scroll views are skipped
    /// for the off-screen part (a map with 300 pads is meant to scroll).
    static func layoutProblems(_ app: XCUIApplication) -> [LayoutProblem] {
        guard let root = try? app.snapshot() else { return [] }
        let window = app.windows.firstMatch.frame.isEmpty ? root.frame : app.windows.firstMatch.frame
        let bounds = window.insetBy(dx: -1, dy: -1)
        // Face ID phones (height >= 812 pt) have a 34 pt home-bar inset; the SE has none.
        let homeBarTop = window.height >= 812 ? window.maxY - 21 : window.maxY
        let tappablePrefixes = ["button.", "tab.", "lane.", "pad.", "booster.", "toggle.", "link."]
        var problems: [LayoutProblem] = []

        func walk(_ node: XCUIElementSnapshot, inScroll: Bool) {
            let scrolls = inScroll || [.scrollView, .collectionView, .table].contains(node.elementType)
            let id = node.identifier
            let frame = node.frame
            // The board carries the pond picture, which runs past the screen edges on purpose.
            if !id.isEmpty, !frame.isEmpty, !id.hasPrefix("screen."), id != "play.board" {
                if !inScroll, !bounds.contains(frame) {
                    problems.append(LayoutProblem(id: id, frame: frame, what: "is cut off / off-screen"))
                }
                if tappablePrefixes.contains(where: { id.hasPrefix($0) }),
                   frame.maxY > homeBarTop + 0.5, frame.minY < window.maxY, !inScroll {
                    problems.append(LayoutProblem(id: id, frame: frame, what: "reaches into the home bar"))
                }
            }
            for child in node.children { walk(child, inScroll: scrolls) }
        }
        walk(root, inScroll: false)
        return problems
    }

    /// Records layout problems as failures plus a text attachment, so they show up in the CI log.
    static func assertLayout(_ app: XCUIApplication, name: String, in test: XCTestCase,
                             file: StaticString = #filePath, line: UInt = #line) {
        let problems = layoutProblems(app)
        guard !problems.isEmpty else { return }
        let text = problems.map { $0.description }.joined(separator: "\n")
        let attachment = XCTAttachment(string: text)
        attachment.name = name + "_layout"
        attachment.lifetime = .keepAlways
        test.add(attachment)
        if let dir = screenshotDir {
            try? text.write(to: dir.appendingPathComponent(name + "_layout.txt"), atomically: true, encoding: .utf8)
        }
        XCTFail("QA layout \(name): \(problems.count) problem(s)\n\(text)", file: file, line: line)
    }

    // MARK: Play field check

    /// The play field must show something: the middle of the screen has many colors, no single one filling it.
    /// (The ids of lanes and pads exist even when SpriteKit draws nothing, which once hid a plain grey field.)
    static func assertFieldIsDrawn(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return XCTFail("no screenshot") }
        let area = CGRect(x: Double(image.width) * 0.1, y: Double(image.height) * 0.2,
                          width: Double(image.width) * 0.8, height: Double(image.height) * 0.5)
        let side = 100
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let part = image.cropping(to: area),
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return XCTFail("no pixels") }
        context.draw(part, in: CGRect(x: 0, y: 0, width: side, height: side))
        var counts: [Int: Int] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) {
            counts[Int(pixels[i] / 16) << 8 | Int(pixels[i + 1] / 16) << 4 | Int(pixels[i + 2] / 16), default: 0] += 1
        }
        let most = (counts.values.max() ?? 0) * 100 / (side * side)
        print("[FIELD] \(name): \(counts.count) colors, biggest \(most)%")
        XCTAssertTrue(counts.count > 40 && most < 60, "\(name): the play field looks empty (\(counts.count) colors, biggest \(most)%)",
                      file: file, line: line)
    }

    // MARK: Play helpers

    /// Taps line `index`: by `lane.N` id when the play agent exposes it, else by position from the play layout.
    static func tapLane(_ index: Int, lanes: Int, app: XCUIApplication) {
        let lane = app.descendants(matching: .any)["lane.\(index)"].firstMatch
        if lane.exists, !lane.frame.isEmpty {
            lane.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            return
        }
        // Fallback: the lanes are the bottom strip of the SpriteKit scene (100-148 pt high). `board` holds the scene
        // plus the booster row (about 66 pt) under it; without `board`, guess from the window.
        let board = app.descendants(matching: .any)["board"].firstMatch
        let window = app.windows.firstMatch.frame
        let hasBoard = board.exists && !board.frame.isEmpty
        let area = hasBoard ? board.frame : window
        let laneWidth = min(92, (area.width - 20) / CGFloat(max(1, lanes)))
        let x = area.midX + (CGFloat(index) - CGFloat(lanes - 1) / 2) * laneWidth
        let sceneBottom = hasBoard ? area.maxY - 66 : window.maxY - (50 + 66 + (window.height >= 812 ? 34 : 0))
        let y = sceneBottom - 45
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap()
    }

    /// Ids that mean "the level is over and won".
    static func winElement(_ app: XCUIApplication) -> XCUIElement {
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", ["screen.win", "screen.result", "button.next"])).firstMatch
    }
}
