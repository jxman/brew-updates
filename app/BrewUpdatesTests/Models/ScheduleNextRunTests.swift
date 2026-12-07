import Foundation
import Testing

@Suite("Next run of a gated schedule")
struct ScheduleNextRunTests {
    private static let zone = TimeZone(identifier: "America/New_York")!

    private static func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private static func gated(hour: Int, minute: Int = 0) -> Schedule {
        Schedule(intervals: [CalendarInterval(minute: minute, hour: hour)], scriptArguments: [], isGated: true)
    }

    private static func next(_ schedule: Schedule, at now: Date, lastRunDay: String?) -> Date? {
        schedule.nextRun(after: now, in: zone, lastRunDay: lastRunDay)
    }

    @Test func beforeTheTimeItIsTodaysTime() {
        let now = Self.date(12, 7, 6)
        #expect(Self.next(Self.gated(hour: 8), at: now, lastRunDay: "20261206") == Self.date(12, 7, 8))
    }

    @Test func afterTodaysRunItIsTomorrow() {
        // The run happened at 12:00, so a schedule moved to 22:20 doesn't fire again today
        let now = Self.date(12, 6, 22, 29)
        #expect(Self.next(Self.gated(hour: 22, minute: 20), at: now, lastRunDay: "20261206") == Self.date(12, 7, 22, 20))
    }

    @Test func dueButNotStartedWaitsForTheNextHalfHour() {
        // 22:20 has passed and nothing ran today: the 22:50 start is the next chance
        let now = Self.date(12, 6, 22, 31)
        #expect(Self.next(Self.gated(hour: 22, minute: 20), at: now, lastRunDay: nil) == Self.date(12, 6, 22, 50))
        #expect(Self.next(Self.gated(hour: 22, minute: 20), at: now, lastRunDay: "20261205") == Self.date(12, 6, 22, 50))
        // At 22:55 the next start is 23:20
        #expect(Self.next(Self.gated(hour: 22, minute: 20), at: Self.date(12, 6, 22, 55), lastRunDay: nil) == Self.date(12, 6, 23, 20))
    }

    @Test func notYetDueTodayIsTheScheduledTime() {
        #expect(Self.next(Self.gated(hour: 22, minute: 20), at: Self.date(12, 6, 12), lastRunDay: "20261205") == Self.date(12, 6, 22, 20))
    }

    @Test func weeklyScheduleOnAnOffDayIsTheNextWeekday() {
        // Dec 6 2026 is a Sunday (launchd weekday 0); on Monday the next one is Dec 13
        let sundays = Schedule(intervals: [CalendarInterval(minute: 0, hour: 8, weekday: 0)], scriptArguments: [], isGated: true)
        #expect(Self.next(sundays, at: Self.date(12, 7, 9), lastRunDay: "20261206") == Self.date(12, 13, 8))
    }

    @Test func plistsFromBeforeGatingKeepTheirOwnTimes() {
        let ungated = Schedule(intervals: [CalendarInterval(minute: 0, hour: 8)], scriptArguments: [])
        #expect(Self.next(ungated, at: Self.date(12, 6, 22), lastRunDay: "20261206") == Self.date(12, 7, 8))
    }

    @Test func stampsDaysInTheScheduleZone() {
        // 03:00 UTC on Dec 7 is still Dec 6 in New York
        let instant = Date(timeIntervalSince1970: 1_796_612_400)
        #expect(Schedule.dayStamp(instant, in: Self.zone) == "20261206")
        #expect(Schedule.dayStamp(instant, in: TimeZone(identifier: "UTC")!) == "20261207")
    }
}

@Suite("Saving a schedule on a day that has already run")
struct ScheduleReopenTests {
    private static let zone = TimeZone(identifier: "America/New_York")!

    private static func date(_ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: hour, minute: minute))!
    }

    private static func daily(_ hour: Int, _ minute: Int = 0) -> Schedule {
        Schedule(intervals: [CalendarInterval(minute: minute, hour: hour)], scriptArguments: [], isGated: true)
    }

    private static func reopens(_ new: Schedule, old: Schedule?, now: Date, lastRunDay: String? = "20261206") -> Bool {
        new.reopensToday(replacing: old, now: now, timeZone: zone, lastRunDay: lastRunDay)
    }

    @Test func aLaterTimeTodayRunsAgain() {
        #expect(Self.reopens(Self.daily(22, 20), old: Self.daily(8), now: Self.date(12, 30)))
    }

    @Test func aTimeThatHasPassedWaitsForTomorrow() {
        #expect(!Self.reopens(Self.daily(22, 20), old: Self.daily(8), now: Self.date(22, 29)))
        #expect(!Self.reopens(Self.daily(7), old: Self.daily(8), now: Self.date(12, 30)))
    }

    @Test func onlyWhenTheScheduleChangedAndTodayHasRun() {
        // Same times (only options or the zone setting changed)
        #expect(!Self.reopens(Self.daily(22, 20), old: Self.daily(22, 20), now: Self.date(12, 30)))
        // Nothing has run today, so there is nothing to reopen
        #expect(!Self.reopens(Self.daily(22, 20), old: Self.daily(8), now: Self.date(12, 30), lastRunDay: "20261205"))
        #expect(!Self.reopens(Self.daily(22, 20), old: Self.daily(8), now: Self.date(12, 30), lastRunDay: nil))
    }

    @Test func aWeeklyScheduleNeedsTodayToBeOneOfItsDays() {
        // Dec 6 2026 is a Sunday (0); Mondays don't reopen today
        let mondays = Schedule(intervals: [CalendarInterval(minute: 0, hour: 22, weekday: 1)], scriptArguments: [], isGated: true)
        let sundays = Schedule(intervals: [CalendarInterval(minute: 0, hour: 22, weekday: 0)], scriptArguments: [], isGated: true)
        #expect(!Self.reopens(mondays, old: Self.daily(8), now: Self.date(12, 30)))
        #expect(Self.reopens(sundays, old: Self.daily(8), now: Self.date(12, 30)))
    }
}
