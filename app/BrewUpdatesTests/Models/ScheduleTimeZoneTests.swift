import Foundation
import Testing

@Suite("Schedule time zone")
struct ScheduleTimeZoneTests {
    private let eastern = TimeZone(identifier: "America/New_York")!
    private let toronto = TimeZone(identifier: "America/Toronto")!
    private let pacific = TimeZone(identifier: "America/Los_Angeles")!
    /// 2026-12-02 12:00 UTC: winter everywhere in North America
    private let winter = Date(timeIntervalSince1970: 1_796_212_800)

    @Test func configValuesRoundTrip() {
        #expect(ScheduleTimeZone(configValue: ScheduleTimeZone.fixed("Europe/Paris").configValue) == .fixed("Europe/Paris"))
        #expect(ScheduleTimeZone.followMac.configValue == "local")
        #expect(ScheduleTimeZone(configValue: nil) == .followMac)
    }

    @Test func followMacResolvesToTheMacsZone() {
        #expect(ScheduleTimeZone.followMac.resolved(mac: pacific) == pacific)
        #expect(ScheduleTimeZone.fixed("America/New_York").resolved(mac: pacific) == eastern)
    }

    // MARK: Asking about a change

    @Test func asksWhenTheMacIsInAnotherZone() {
        let change = TimeZoneChange.detect(
            setting: .fixed("America/New_York"), mac: pacific, answeredFor: nil, askEnabled: true, now: winter
        )
        #expect(change == TimeZoneChange(schedule: eastern, mac: pacific))
    }

    @Test func staysQuietWhenThereIsNothingToAskOrItWasAnswered() {
        let fixed = ScheduleTimeZone.fixed("America/New_York")
        // Following the Mac never needs asking
        #expect(TimeZoneChange.detect(setting: .followMac, mac: pacific, answeredFor: nil,
                                     askEnabled: true, now: winter) == nil)
        // Asking is turned off
        #expect(TimeZoneChange.detect(setting: fixed, mac: pacific, answeredFor: nil, askEnabled: false, now: winter) == nil)
        // Already answered for this zone ("keep")
        #expect(TimeZoneChange.detect(setting: fixed, mac: pacific, answeredFor: "America/Los_Angeles",
                                      askEnabled: true, now: winter) == nil)
        // Home
        #expect(TimeZoneChange.detect(setting: fixed, mac: eastern, answeredFor: nil, askEnabled: true, now: winter) == nil)
        // Toronto's clock matches New York's, so there's nothing to adjust
        #expect(TimeZoneChange.detect(setting: fixed, mac: toronto, answeredFor: nil, askEnabled: true, now: winter) == nil)
    }

    @Test func asksAgainForADifferentZone() {
        let change = TimeZoneChange.detect(
            setting: .fixed("America/New_York"), mac: TimeZone(identifier: "Europe/Paris")!,
            answeredFor: "America/Los_Angeles", askEnabled: true, now: winter
        )
        #expect(change != nil)
    }

    // MARK: Wording

    @Test func showsTheScheduledTimeOnBothClocks() {
        let change = TimeZoneChange(schedule: eastern, mac: pacific)
        let times = change.times(hour: 8, minute: 0, now: winter, locale: Locale(identifier: "en_US"))
        // macOS puts a narrow no-break space before AM/PM
        #expect(times.scheduled.replacingOccurrences(of: "\u{202F}", with: " ") == "8:00 AM")
        #expect(times.here.replacingOccurrences(of: "\u{202F}", with: " ") == "5:00 AM")
    }

    @Test func namesTheZone() {
        #expect(TimeZoneChange.name(of: eastern, locale: Locale(identifier: "en_US")) == "Eastern Time")
    }
}
