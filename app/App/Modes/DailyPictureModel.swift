import Combine
import Foundation

/// The Daily Picture: today's puzzle (made off the main thread, tomorrow's made ahead), the streak and the week row.
/// The day is `PictureGenerator.dayNumber()`, not the seed AppShell puts into a session (kit difference 1).
/// The streak itself lives in the kit's Economy (dailyDoneKeys, dailyStreak).
@MainActor
final class DailyPictureModel: ObservableObject {
    @Published private(set) var day: Int
    /// nil while today's puzzle is still being made. Call `prepare()` when Home appears.
    @Published private(set) var level: GeneratedLevel?

    private let pictures: [Picture]
    private let economy: Economy
    private let now: () -> Date
    private var made: [Int: GeneratedLevel] = [:]
    private var making: Set<Int> = []
    private var watcher: AnyCancellable?

    init(pictures: [Picture], economy: Economy, now: @escaping () -> Date = { Date() }) {
        self.pictures = pictures
        self.economy = economy
        self.now = now
        day = PictureGenerator.dayNumber(for: now())
        watcher = economy.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    var isDoneToday: Bool { return economy.isDailyDone(now: now()) }

    /// Broken when neither today nor yesterday was solved.
    var streak: Int { return economy.currentStreak(now: now()) }

    var weekSlots: [DailySlot] { return DailyWeek.slots(streak: streak, doneToday: isDoneToday) }

    /// Seconds until the next picture, for "Next picture in {t}".
    var secondsUntilNext: Int {
        let date = now()
        let calendar = DayClock.calendar
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) else { return 0 }
        return max(0, Int(tomorrow.timeIntervalSince(date).rounded(.up)))
    }

    /// Makes today's puzzle (and tomorrow's) in the background. Cheap to call often.
    func prepare() {
        let today = PictureGenerator.dayNumber(for: now())
        if today != day {
            day = today
            level = nil
        }
        if let ready = made[today] {
            level = ready
        }
        make(today)
        make(today + 1)
        // Keep only today and tomorrow.
        for key in made.keys where key < today { made[key] = nil }
    }

    private func make(_ target: Int) {
        guard made[target] == nil, !making.contains(target), !pictures.isEmpty else { return }
        making.insert(target)
        let source = pictures
        Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                return PictureGenerator.daily(source, day: target)
            }.value
            guard let self = self else { return }
            self.making.remove(target)
            self.made[target] = result
            if target == self.day { self.level = result }
        }
    }

    /// Records today's win once. Returns the streak after it and whether this was a new win today.
    /// `playedDay`: the day of the picture that was played (PlaySession.seed). A win after midnight counts for that day.
    func recordWin(playedDay: Int? = nil) -> (streak: Int, isNew: Bool) {
        var date = now()
        let today = PictureGenerator.dayNumber(for: date)
        if let played = playedDay, played == today - 1,
           let earlier = DayClock.calendar.date(byAdding: .day, value: -1, to: date) {
            date = earlier
        }
        guard !economy.isDailyDone(now: date) else { return (economy.currentStreak(now: date), false) }
        let streak = economy.recordDailyWin(now: date)
        return (streak, true)
    }
}
