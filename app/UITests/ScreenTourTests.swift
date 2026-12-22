import XCTest

/// (1) Opens every screen of 06_SCREENS by launch argument and saves `NN_name.png`.
/// (5) Checks that no element with an id is cut off or sits in the home bar.
@MainActor
final class ScreenTourTests: XCTestCase {
    func testEveryScreen() {
        continueAfterFailure = true
        for screen in ScreenCatalog.all {
            XCTContext.runActivity(named: screen.shot) { _ in
                visit(screen)
            }
        }
    }

    private func visit(_ screen: ScreenCase) {
        let app = UITestKit.launch(screen.args)
        let found = UITestKit.waitForScreen(app, id: screen.expect, timeout: 8)
        // Splash is short on purpose: take it as soon as it is there.
        UITestKit.settle(screen.shot == "01_splash" ? 0.3 : 1.2)
        UITestKit.shot(screen.shot, in: self)
        if !found {
            let ids = visibleIds(app)
            XCTFail("QA \(screen.shot): \(screen.expect ?? "screen.*") not found with \(screen.args). Ids on screen: \(ids)")
        }
        if screen.shot != "01_splash" {
            UITestKit.assertLayout(app, name: screen.shot, in: self)
        }
        app.terminate()
    }

    private func visibleIds(_ app: XCUIApplication) -> [String] {
        guard let root = try? app.snapshot() else { return [] }
        var ids: [String] = []
        func walk(_ node: XCUIElementSnapshot) {
            if !node.identifier.isEmpty { ids.append(node.identifier) }
            node.children.forEach(walk)
        }
        walk(root)
        return Array(Set(ids)).sorted().prefix(40).map { $0 }
    }
}
