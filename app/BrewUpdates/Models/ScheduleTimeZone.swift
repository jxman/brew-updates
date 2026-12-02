import Foundation

/// Which time zone the schedule's "8:00 AM" is in, stored as `SCHEDULE_TIMEZONE` in
/// `~/.brew_update_config` (the script reads the same key).
///
/// launchd can only fire at times in the Mac's own time zone, and keeps using the zone it saw
/// at login. So the LaunchAgent wakes the script every half hour and the script decides, in
/// this zone, whether the scheduled time has come (`--scheduled-gate`).
enum ScheduleTimeZone: Sendable, Equatable {
    /// Whatever zone the Mac is in right now: 8 AM stays 8 AM wherever you travel
    case followMac
    /// An IANA identifier such as `America/New_York`, e.g. your home zone
    case fixed(String)

    static let configKey = "SCHEDULE_TIMEZONE"
    /// What the config stores for `followMac`
    static let followMacValue = "local"

    /// Reads the config value. Missing, `local`, or a name that isn't a time zone all mean
    /// "follow this Mac", the same fallback the script uses.
    init(configValue: String?) {
        if let value = configValue, value != Self.followMacValue, Self.isValid(value) {
            self = .fixed(value)
        } else {
            self = .followMac
        }
    }

    var configValue: String {
        switch self {
        case .followMac: Self.followMacValue
        case .fixed(let identifier): identifier
        }
    }

    /// The script accepts only these characters, and the zone has to exist on this Mac
    static func isValid(_ identifier: String) -> Bool {
        identifier.wholeMatch(of: #/[A-Za-z0-9_+\/-]+/#) != nil && TimeZone(identifier: identifier) != nil
    }

    /// The zone the schedule's time is in. `mac` is the Mac's current zone.
    func resolved(mac: TimeZone = .autoupdatingCurrent) -> TimeZone {
        switch self {
        case .followMac: mac
        case .fixed(let identifier): TimeZone(identifier: identifier) ?? mac
        }
    }

    /// Pinned to the Mac's current zone, the default at setup
    static func fixedToMac(_ mac: TimeZone = .autoupdatingCurrent) -> ScheduleTimeZone {
        .fixed(mac.identifier)
    }
}

/// The Mac is in a different time zone than the schedule's, and the user hasn't said what to do
/// about it yet. Shown as a banner and a notification: "Run at 8:00 AM here" or "Keep it".
struct TimeZoneChange: Sendable, Equatable {
    let schedule: TimeZone
    let mac: TimeZone

    /// A change to ask about, or nil when there's nothing to ask: the schedule follows the Mac,
    /// the user turned the question off, the clocks agree right now (e.g. New York and Toronto),
    /// or they already answered for this very zone.
    static func detect(
        setting: ScheduleTimeZone,
        mac: TimeZone,
        answeredFor: String?,
        askEnabled: Bool,
        now: Date = .now
    ) -> TimeZoneChange? {
        guard askEnabled, case .fixed = setting else { return nil }
        let scheduleZone = setting.resolved(mac: mac)
        guard scheduleZone.secondsFromGMT(for: now) != mac.secondsFromGMT(for: now) else { return nil }
        guard answeredFor != mac.identifier else { return nil }
        return TimeZoneChange(schedule: scheduleZone, mac: mac)
    }

    /// The scheduled time of day, today, as an instant.
    func scheduledInstant(hour: Int, minute: Int, now: Date = .now) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = schedule
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
    }

    /// "8:00 AM Eastern Time" and "5:00 AM" (the same moment on this Mac's clock)
    func times(hour: Int, minute: Int, now: Date = .now, locale: Locale = .current) -> (scheduled: String, here: String) {
        let instant = scheduledInstant(hour: hour, minute: minute, now: now)
        let scheduled = instant.formatted(Date.FormatStyle(time: .shortened, locale: locale, timeZone: schedule))
        let here = instant.formatted(Date.FormatStyle(time: .shortened, locale: locale, timeZone: mac))
        return (scheduled, here)
    }

    /// "Eastern Time" for `America/New_York`
    static func name(of zone: TimeZone, locale: Locale = .current) -> String {
        zone.localizedName(for: .generic, locale: locale) ?? zone.identifier
    }
}
