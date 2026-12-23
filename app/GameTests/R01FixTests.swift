import XCTest
@testable import LicketyFrogs

/// One test for each R01 fix that can be checked without a screen.
@MainActor
final class R01FixTests: XCTestCase {
    private func pictures() throws -> [Picture] {
        let url = try XCTUnwrap(Bundle(for: R01FixTests.self).url(forResource: "pictures", withExtension: "txt"))
        return Picture.parse(try String(contentsOf: url, encoding: .utf8))
    }

    private func makeEconomy() -> (Economy, SaveStore) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let save = SaveStore(folder: folder)
        return (Economy(save: save, config: RemoteConfig(hostedURL: nil), analytics: ConsoleAnalytics()), save)
    }

    /// B-001: a new picture lies on top of what is left, and nothing that was there is lost.
    func testB001_waveGoesOnTop() throws {
        let run = CandyRainModel(pictures: try pictures(), seed: 4_242)
        let first = run.definition
        let next = run.addWave(run.startState, to: first)
        XCTAssertEqual(run.waveCount, 2)
        XCTAssertGreaterThan(next.0.total, first.total)
        for x in first.cells.indices {
            XCTAssertEqual(Array(next.0.cells[x].prefix(first.cells[x].count)), first.cells[x], "column \(x)")
        }
        for q in first.lines.indices {
            XCTAssertEqual(Array(next.0.lines[q].prefix(first.lines[q].count)), first.lines[q], "line \(q)")
        }
    }

    /// B-003: the pond has room for 7 pads, so nobody may pay for an eighth.
    func testB003_noRescueWithSevenPads() {
        XCTAssertNil(RescueRules.offer(isRain: false, revivesUsed: 0, padCount: 7, game: FrogRules(), ads: AdRules()))
        XCTAssertNotNil(RescueRules.offer(isRain: false, revivesUsed: 0, padCount: 6, game: FrogRules(), ads: AdRules()))
    }

    /// B-012: won at 00:02, started at 23:58: it counts for yesterday and today's picture stays open.
    func testB012_winAfterMidnight() {
        let (economy, _) = makeEconomy()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let model = DailyPictureModel(pictures: [], economy: economy, now: { now })
        let today = PictureGenerator.dayNumber(for: now)
        XCTAssertTrue(model.recordWin(playedDay: today - 1).isNew)
        XCTAssertFalse(model.isDoneToday)
        XCTAssertEqual(model.recordWin(playedDay: today).streak, 2)
    }

    /// B-013: setting the clock back pays nothing.
    func testB013_clockBack() {
        let (economy, _) = makeEconomy()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertGreaterThan(economy.claimPassGift(isPass: true, now: now), 0)
        XCTAssertEqual(economy.claimPassGift(isPass: true, now: now.addingTimeInterval(-86_400)), 0)
        XCTAssertEqual(economy.claimPassGift(isPass: true, now: now), 0)
        XCTAssertGreaterThan(economy.claimPassGift(isPass: true, now: now.addingTimeInterval(86_400)), 0)
    }

    /// B-009: the crown is only worn while the pass runs.
    func testB009_crownNeedsPass() {
        let (_, save) = makeEconomy()
        save.update { $0.selectedSkin = "crown" }
        XCTAssertEqual(LFPrefs.hat(save, isPass: true), "crown")
        XCTAssertEqual(LFPrefs.hat(save, isPass: false), "")
    }

    /// R01-01: the tongue spring with the scene's longest frame (0.048 s) must not run away.
    func testR01_01_springIsStableInSlowFrames() {
        let dt: CGFloat = 0.048
        let steps = max(1, Int((dt / FrogTiming.springStep).rounded(.up)))
        let h = dt / CGFloat(steps)
        var x: CGFloat = 0, v: CGFloat = 0, worst: CGFloat = 0
        for frame in 0..<40 {
            let target: CGFloat = (frame / 2) % 2 == 0 ? 200 : 0
            for _ in 0..<steps {
                v += ((target - x) * FrogTiming.tongueSpring - v * FrogTiming.tongueDamping) * h
                x += v * h
            }
            worst = max(worst, abs(x))
        }
        XCTAssertLessThan(worst, 400)
    }
}
