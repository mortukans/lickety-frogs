import XCTest

/// Helpers for the R01 review captures. They only drive the app from outside; the app itself is not changed.
@MainActor
enum Review {
    static var dir: URL? { UITestKit.screenshotDir }

    // MARK: Recording (tools/capture/recorder.sh on the Mac listens to these files)

    private static var recording = ""
    private static var began = Date()

    static func startRecording(_ name: String) {
        guard let dir = dir else { return }
        stopRecording()
        recording = name
        try? Data(name.utf8).write(to: dir.appendingPathComponent("rec-want"))
        let on = dir.appendingPathComponent("rec-on-" + name)
        let limit = Date().addingTimeInterval(45)
        while !FileManager.default.fileExists(atPath: on.path), Date() < limit { Thread.sleep(forTimeInterval: 0.1) }
        began = Date()
        note("recording on")
    }

    /// One line for video/INDEX.md: seconds since the recording began.
    static func note(_ text: String) {
        guard let dir = dir, !recording.isEmpty else { return }
        let seconds = Int(Date().timeIntervalSince(began))
        append(String(format: "%@\t%d:%02d\t%@\n", recording, seconds / 60, seconds % 60, text), to: dir.appendingPathComponent("index.tsv"))
    }

    static func stopRecording() {
        guard let dir = dir, !recording.isEmpty else { return }
        note("end")
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("rec-want"))
        let on = dir.appendingPathComponent("rec-on-" + recording)
        let limit = Date().addingTimeInterval(60)
        while FileManager.default.fileExists(atPath: on.path), Date() < limit { Thread.sleep(forTimeInterval: 0.1) }
        recording = ""
    }

    static func fact(_ text: String) {
        print("[REVIEW] " + text)
        if let dir = dir { append(text + "\n", to: dir.appendingPathComponent("facts.txt")) }
    }

    private static func append(_ text: String, to url: URL) {
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(Data(text.utf8)); try? handle.close()
        } else { try? Data(text.utf8).write(to: url) }
    }

    // MARK: Elements

    static func el(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        return app.descendants(matching: .any)[id].firstMatch
    }

    @discardableResult
    static func tap(_ app: XCUIApplication, _ id: String, wait: TimeInterval = 4) -> Bool {
        let element = el(app, id)
        guard element.waitForExistence(timeout: wait), !element.frame.isEmpty else { note("NOT FOUND: \(id)"); return false }
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        note("tap \(id)")
        return true
    }

    static func ids(_ app: XCUIApplication) -> Set<String> {
        guard let root = try? app.snapshot() else { return [] }
        var found: Set<String> = []
        func walk(_ node: XCUIElementSnapshot) {
            if !node.identifier.isEmpty { found.insert(node.identifier) }
            node.children.forEach(walk)
        }
        walk(root)
        return found
    }

    // MARK: Play

    /// The tap points of all lines, read once, so a tap costs no search.
    static func lanePoints(_ app: XCUIApplication) -> [CGPoint] {
        guard el(app, "lane.0").waitForExistence(timeout: 10), let root = try? app.snapshot() else { return [] }
        var points: [Int: CGPoint] = [:]
        func walk(_ node: XCUIElementSnapshot) {
            if node.identifier.hasPrefix("lane."), let n = Int(node.identifier.dropFirst(5)) {
                points[n] = CGPoint(x: node.frame.midX, y: node.frame.minY + node.frame.height * 0.35)
            }
            node.children.forEach(walk)
        }
        walk(root)
        return points.keys.sorted().compactMap { points[$0] }
    }

    static func tap(_ app: XCUIApplication, at point: CGPoint) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
    }

    /// The candy picture, small and grey: two equal ones in a row mean that nobody is eating.
    private static func boardPixels() -> [UInt8] {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return [] }
        let w = Double(image.width), h = Double(image.height), side = 48
        var pixels = [UInt8](repeating: 0, count: side * side)
        guard let part = image.cropping(to: CGRect(x: w * 0.18, y: h * 0.17, width: w * 0.64, height: h * 0.31)),
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        context.draw(part, in: CGRect(x: 0, y: 0, width: side, height: side))
        return pixels
    }

    static func waitSettled(limit: TimeInterval = 9) {
        Thread.sleep(forTimeInterval: 0.7)
        let end = Date().addingTimeInterval(limit)
        var last = boardPixels(), equal = 0
        while Date() < end {
            Thread.sleep(forTimeInterval: 0.25)
            let now = boardPixels()
            let changed = zip(last, now).filter { abs(Int($0) - Int($1)) > 22 }.count
            equal = changed <= 6 ? equal + 1 : 0
            if equal >= 2 { return }
            last = now
        }
    }

    /// Plays an order of lines. Stops early when a card or ad covers the field.
    static func play(_ app: XCUIApplication, _ taps: String, during: ((Int) -> Void)? = nil) {
        let points = lanePoints(app)
        for (step, char) in taps.enumerated() {
            guard let line = Int(String(char)), points.indices.contains(line) else { continue }
            tap(app, at: points[line])
            during?(step)
            waitSettled()
        }
    }

    /// Closes the cards that can cover a fresh level. Returns what was closed.
    @discardableResult
    static func closeIntroCards(_ app: XCUIApplication, shot: String? = nil, in test: XCTestCase? = nil) -> [String] {
        var closed: [String] = []
        for _ in 0..<4 {
            let now = ids(app)
            guard let id = ["button.feed", "button.gotit"].first(where: { now.contains($0) }) else { break }
            let card = now.filter { ["screen.twist", "screen.unlock", "screen.onboarding"].contains($0) }.sorted().first ?? id
            note("card \(card)")
            if let shot = shot, let test = test { UITestKit.shot("\(shot)-card\(closed.isEmpty ? "" : "\(closed.count + 1)")", in: test) }
            closed.append(card)
            tap(app, id)
            Thread.sleep(forTimeInterval: 0.9)
        }
        return closed
    }

    /// Restore and Subscribe open Apple's sign-in window in a simulator without an account. Take a picture and cancel it.
    static func cancelAppleWindow(_ app: XCUIApplication, shot: String, in test: XCTestCase) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for host in [springboard, app] {
            let cancel = host.buttons["Cancel"].firstMatch
            if cancel.waitForExistence(timeout: 3) {
                note("Apple window: cancelled"); UITestKit.shot(shot, in: test); cancel.tap(); Thread.sleep(forTimeInterval: 1.5)
                UITestKit.shot(shot + "-after-cancel", in: test)
                return
            }
        }
        fact("\(shot): no Apple window")
    }

    // MARK: Ads and system questions (live mode, Google test ads)

    private static let closeLabels = ["Close Advertisement", "Close Ad", "Close ad", "Close", "Dismiss", "Skip Ad", "Skip", "Close Interstitial", "Close button"]

    /// Waits for the result after a level: closes test ads (never taps inside one) and answers system questions.
    /// Returns the id of the card that came up, or nil.
    static func waitForResult(_ app: XCUIApplication, limit: TimeInterval = 100, consent: Bool = false, in test: XCTestCase) -> String? {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let results = ["screen.win", "screen.rescue", "screen.lost", "screen.rainover", "screen.reminder", "screen.paywall", "screen.gift"]
        let end = Date().addingTimeInterval(limit)
        var adSeen = false
        var mayAsk = consent   // Google keeps an invisible copy of its form around, so look for it only when it is due
        while Date() < end {
            if app.state != .runningForeground { note("app left the foreground, coming back"); app.activate() }
            let alert = springboard.alerts.firstMatch
            if alert.exists {
                note("system question: \(alert.label)")
                UITestKit.shot("system-question", in: test)
                for name in ["Ask App Not to Track", "Don’t Allow", "Don't Allow", "Not Now", "Allow"] where alert.buttons[name].firstMatch.exists {
                    alert.buttons[name].firstMatch.tap(); note("answered: \(name)"); break
                }
            }
            // Google's consent form (EU). Agree in this simulator, otherwise the test ads that must be recorded never load.
            if mayAsk, let agree = ["Consent", "Accept all", "Agree"].lazy.map({ app.buttons[$0].firstMatch }).first(where: { $0.exists && $0.frame.minY > 0 && $0.frame.minX >= 0 }) {
                note("consent form"); UITestKit.shot("live-consent-form", in: test); Thread.sleep(forTimeInterval: 2)
                agree.tap(); mayAsk = false; note("consent form answered: \(agree.label)"); Thread.sleep(forTimeInterval: 1.5)
            }
            let now = ids(app)
            if let id = results.first(where: { now.contains($0) }) { note(id); return id }
            if !now.contains("screen.play"), !now.contains("screen.rainplay") || adSeen || now.isEmpty {
                if !adSeen { adSeen = true; note("full screen ad"); UITestKit.shot("live-ad", in: test) }
                if let button = closeLabels.lazy.map({ app.buttons[$0].firstMatch }).first(where: { $0.exists && $0.isHittable }) {
                    button.tap(); note("ad closed")
                }
            }
            // An ad whose close button has no name: try the two top corners, where Google puts it.
            let late = limit - end.timeIntervalSinceNow
            if limit > 60, late > 40, Int(late) % 9 == 0, !now.contains("lane.0") {
                let size = app.windows.firstMatch.frame.size
                tap(app, at: CGPoint(x: Int(late) % 2 == 0 ? size.width - 28 : 28, y: 62)); note("tried a top corner to close the ad")
            }
            Thread.sleep(forTimeInterval: 0.6)
        }
        fact("no result card after \(Int(limit)) s; ids: \(ids(app).sorted().prefix(20))")
        UITestKit.shot("stuck-\(Int(Date().timeIntervalSince1970))", in: test)
        return nil
    }
}
