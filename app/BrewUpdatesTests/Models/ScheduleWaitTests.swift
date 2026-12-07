import Foundation
import Testing

@Suite("Schedule wait")
struct ScheduleWaitTests {
    @Test func readsTheScriptsFile() throws {
        let wait = try #require(ScheduleWait.parse("1796577024 network\n"))
        #expect(wait.since == Date(timeIntervalSince1970: 1_796_577_024))
        #expect(wait.reason == .network)
        #expect(wait.title == "Waiting for the network")

        let wake = try #require(ScheduleWait.parse("1796577025 background-wake"))
        #expect(wake.reason == .backgroundWake)
        #expect(wake.title == "Waiting for the Mac to wake fully")
    }

    @Test func acceptsTheDayTheScriptAdds() throws {
        let wait = try #require(ScheduleWait.parse("1796577024 background-wake 20261206\n"))
        #expect(wait.reason == .backgroundWake)
    }

    @Test func aWaitEndsWhenItsDayDoes() throws {
        let zone = TimeZone(identifier: "America/New_York")!
        // 22:52 on Dec 6 in New York
        let wait = try #require(ScheduleWait.parse("1796615521 background-wake 20261206"))
        #expect(wait.isCurrent(now: wait.since.addingTimeInterval(60 * 60), timeZone: zone))
        // After midnight the run due last night is over
        #expect(!wait.isCurrent(now: wait.since.addingTimeInterval(60 * 60 * 2), timeZone: zone))
    }

    @Test func ignoresAnythingItDoesntRecognise() {
        #expect(ScheduleWait.parse("") == nil)
        #expect(ScheduleWait.parse("network") == nil)
        #expect(ScheduleWait.parse("soon network") == nil)
        // A reason from a newer script
        #expect(ScheduleWait.parse("1796577024 low-power-mode") == nil)
        #expect(ScheduleWait.parse("1796577024 network 20261206 extra") == nil)
    }
}
