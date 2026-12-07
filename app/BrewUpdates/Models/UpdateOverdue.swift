import Foundation

/// Updates that have stopped happening: the schedule has come round several times since the
/// last update ran. The script waits quietly when it can't run (see `ScheduleWait`), so
/// without this nothing would say that days have gone by.
struct UpdateOverdue: Equatable, Sendable {
    /// When the last update finished
    let lastUpdate: Date
    /// Scheduled runs that have come due since then
    let missedRuns: Int

    /// A run due this recently may be about to start, so it doesn't count yet
    static let grace: TimeInterval = 60 * 60
    /// Daily schedules tolerate a couple of bad days; weekly and monthly ones, a single miss
    static let dailyThreshold = 3
    static let sparseThreshold = 2

    /// nil when no schedule exists, no update has run yet, or too few runs were missed
    static func evaluate(lastUpdate: Date?, schedule: Schedule?, now: Date, timeZone: TimeZone) -> UpdateOverdue? {
        guard let lastUpdate, let schedule, !schedule.intervals.isEmpty else { return nil }
        let threshold = schedule.isDaily ? dailyThreshold : sparseThreshold
        let cutoff = now.addingTimeInterval(-grace)
        var missed = 0
        var cursor = lastUpdate
        // Stops at the threshold, so a long absence doesn't walk every day since
        while missed < threshold, let next = schedule.nextRun(after: cursor, in: timeZone), next <= cutoff {
            missed += 1
            cursor = next
        }
        return missed >= threshold ? UpdateOverdue(lastUpdate: lastUpdate, missedRuns: missed) : nil
    }

    var title: String { "Homebrew hasn't been updated lately" }

    func body(now: Date) -> String {
        let days = max(1, Calendar.current.dateComponents([.day], from: lastUpdate, to: now).day ?? 1)
        let ago = days == 1 ? "1 day" : "\(days) days"
        return "The last update was \(ago) ago and \(missedRuns) scheduled runs have since been missed. Open Brew Updates to see why."
    }
}

extension Schedule {
    /// `YYYYMMDD` as the script's marker writes it
    static func dayStamp(_ date: Date, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The next run, taking into account what the script does with a gated schedule: it wakes
    /// every half hour and runs once a day. `lastRunDay` is the day a run last started.
    /// - Already ran today: the next time after today.
    /// - Due today but not started (waiting, or the schedule was only just changed): the next
    ///   half-hourly start.
    func nextRun(after date: Date, in timeZone: TimeZone, lastRunDay: String?) -> Date? {
        guard isGated else { return nextRun(after: date, in: timeZone) }
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        let startOfToday = calendar.startOfDay(for: date)
        if lastRunDay == Self.dayStamp(date, in: timeZone) {
            let endOfToday = calendar.date(byAdding: .day, value: 1, to: startOfToday)?.addingTimeInterval(-1)
            return endOfToday.flatMap { nextRun(after: $0, calendar: calendar) }
        }
        if let due = nextRun(after: startOfToday.addingTimeInterval(-1), calendar: calendar),
           due <= date, calendar.isDate(due, inSameDayAs: date) {
            return nextHalfHourlyStart(after: date)
        }
        return nextRun(after: date, calendar: calendar)
    }

    /// Whether saving `self` in place of `old` should let the script run again today: the days or
    /// times changed, a run already started today, and a time of the new schedule is still ahead.
    /// A time that has already passed today waits for tomorrow, so saving never starts a run on
    /// the spot; and changing only options or the time zone changes nothing.
    func reopensToday(replacing old: Schedule?, now: Date, timeZone: TimeZone, lastRunDay: String?) -> Bool {
        guard intervals != old?.intervals, lastRunDay == Self.dayStamp(now, in: timeZone) else { return false }
        guard let next = nextRun(after: now, in: timeZone) else { return false }
        return Self.dayStamp(next, in: timeZone) == Self.dayStamp(now, in: timeZone)
    }

    /// launchd starts a gated script at the schedule's minute and thirty minutes later, every hour
    private func nextHalfHourlyStart(after date: Date) -> Date? {
        let minute = (intervals.first?.minute ?? 0) % 30
        let starts = [minute, minute + 30].compactMap {
            Calendar.current.nextDate(after: date, matching: DateComponents(minute: $0, second: 0), matchingPolicy: .nextTime)
        }
        return starts.min()
    }

    /// Every interval is "each day at a time", not tied to a weekday or day of the month
    var isDaily: Bool {
        !intervals.isEmpty && intervals.allSatisfy { $0.weekday == nil && $0.day == nil && $0.month == nil }
    }
}
