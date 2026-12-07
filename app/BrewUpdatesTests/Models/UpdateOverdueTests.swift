import Foundation
import Testing

@Suite("Overdue updates")
struct UpdateOverdueTests {
    private static let zone = TimeZone(identifier: "America/New_York")!
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    private static func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private static let daily = Schedule(intervals: [CalendarInterval(minute: 0, hour: 8)], scriptArguments: [])
    private static let sundays = Schedule(intervals: [CalendarInterval(minute: 0, hour: 8, weekday: 0)], scriptArguments: [])

    private static func evaluate(_ schedule: Schedule?, last: Date?, now: Date) -> UpdateOverdue? {
        UpdateOverdue.evaluate(lastUpdate: last, schedule: schedule, now: now, timeZone: zone)
    }

    @Test func dailyTolerates2MissedRunsButNot3() throws {
        let last = Self.date(12, 1, 8, 2)
        // Runs were due Dec 2 and Dec 3 at 8:00
        #expect(Self.evaluate(Self.daily, last: last, now: Self.date(12, 3, 20)) == nil)
        let overdue = try #require(Self.evaluate(Self.daily, last: last, now: Self.date(12, 4, 20)))
        #expect(overdue.missedRuns == 3)
        #expect(overdue.lastUpdate == last)
    }

    @Test func aRunDueAMomentAgoDoesntCountYet() {
        let last = Self.date(12, 1, 8, 2)
        // Dec 4 at 8:30: the third run is half an hour old, so it may be about to start
        #expect(Self.evaluate(Self.daily, last: last, now: Self.date(12, 4, 8, 30)) == nil)
        #expect(Self.evaluate(Self.daily, last: last, now: Self.date(12, 4, 9, 30)) != nil)
    }

    @Test func weeklyAlertsAfterTwoMissedRuns() throws {
        // Sundays: Dec 6 is one, Dec 13 the next
        let last = Self.date(11, 29, 8, 5)
        #expect(Self.evaluate(Self.sundays, last: last, now: Self.date(12, 10, 12)) == nil)
        let overdue = try #require(Self.evaluate(Self.sundays, last: last, now: Self.date(12, 14, 12)))
        #expect(overdue.missedRuns == 2)
    }

    @Test func nothingToReportWithoutAScheduleOrAnUpdate() {
        let now = Self.date(12, 20, 12)
        #expect(Self.evaluate(nil, last: Self.date(12, 1, 8), now: now) == nil)
        #expect(Self.evaluate(Self.daily, last: nil, now: now) == nil)
        #expect(Self.evaluate(Schedule(intervals: [], scriptArguments: []), last: Self.date(12, 1, 8), now: now) == nil)
    }

    @Test func recognisesDailySchedules() {
        #expect(Self.daily.isDaily)
        #expect(!Self.sundays.isDaily)
        #expect(!Schedule(intervals: [CalendarInterval(minute: 0, hour: 8, day: 15)], scriptArguments: []).isDaily)
        #expect(!Schedule(intervals: [], scriptArguments: []).isDaily)
    }

    @Test func describesTheGap() throws {
        let overdue = try #require(Self.evaluate(Self.daily, last: Self.date(12, 1, 8, 2), now: Self.date(12, 5, 12)))
        #expect(overdue.body(now: Self.date(12, 5, 12)).contains("4 days ago"))
        #expect(overdue.body(now: Self.date(12, 5, 12)).contains("3 scheduled runs"))
    }
}
