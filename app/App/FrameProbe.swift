#if DEBUG
import Darwin
import Foundation
import os

/// Debug builds only, and only with `-frameProbe`: how much work one frame of the play field costs.
/// Main-thread CPU time is counted, not the clock, so a busy test Mac does not change the result much.
@MainActor
enum FrameProbe {
    private static let isOn = ProcessInfo.processInfo.arguments.contains("-frameProbe")
    private static let log = Logger(subsystem: "lv.licketyfrogs.app", category: "probe")
    private static var lastCPU = 0.0
    private static var lastAll = 0.0
    private static var lastClock = 0.0
    private static var costs: [Double] = []
    private static var all = 0.0
    private static var late = 0
    private static var number = 0

    /// `-autoTap`: the game taps its own lines, so that no test tool adds work to the app.
    static let isAutoTap = ProcessInfo.processInfo.arguments.contains("-autoTap")
    private static var parts: [String: (count: Int, sum: Double, max: Double)] = [:]

    /// CPU time of one piece of work on the main thread.
    static func part<T>(_ name: String, _ work: () -> T) -> T {
        guard isOn else { return work() }
        let from = seconds(CLOCK_THREAD_CPUTIME_ID)
        let result = work()
        let ms = (seconds(CLOCK_THREAD_CPUTIME_ID) - from) * 1000
        let old = parts[name] ?? (0, 0, 0)
        parts[name] = (old.count + 1, old.sum + ms, Swift.max(old.max, ms))
        return result
    }

    private static func seconds(_ id: clockid_t) -> Double {
        return Double(clock_gettime_nsec_np(id)) / 1_000_000_000
    }

    static func frame(eating: Bool) {
        guard isOn else { return }
        let cpu = seconds(CLOCK_THREAD_CPUTIME_ID), total = seconds(CLOCK_PROCESS_CPUTIME_ID), clock = seconds(CLOCK_UPTIME_RAW)
        defer { lastCPU = cpu; lastAll = total; lastClock = clock }
        guard lastClock > 0, clock - lastClock < 1, eating else { return }
        costs.append((cpu - lastCPU) * 1000)
        all += (total - lastAll) * 1000
        if clock - lastClock > 0.025 { late += 1 }
        guard costs.count == 240 else { return }
        let sorted = costs.sorted()
        number += 1
        let text = String(format: "PROBE %d main ms/frame mean %.2f p50 %.2f p95 %.2f p99 %.2f max %.2f | all threads %.2f | late %d of 240",
                          number, costs.reduce(0, +) / 240, sorted[120], sorted[228], sorted[237], sorted[239], all / 240, late)
        log.notice("\(text, privacy: .public)")
        for (name, p) in parts.sorted(by: { $0.value.sum > $1.value.sum }) {
            let line = String(format: "PART %@ x%d sum %.1f max %.2f ms", name, p.count, p.sum, p.max)
            log.notice("\(line, privacy: .public)")
        }
        parts = [:]
        costs.removeAll(keepingCapacity: true)
        all = 0
        late = 0
    }
}
#endif
