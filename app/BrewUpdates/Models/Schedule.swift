import Foundation

/// One `StartCalendarInterval` entry from the LaunchAgent plist. Missing keys mean "every".
struct CalendarInterval: Sendable, Equatable {
    var minute: Int?
    var hour: Int?
    var day: Int?
    /// launchd weekday: 0 or 7 = Sunday, 1 = Monday ... 6 = Saturday
    var weekday: Int?
    var month: Int?

    init(minute: Int? = nil, hour: Int? = nil, day: Int? = nil, weekday: Int? = nil, month: Int? = nil) {
        self.minute = minute
        self.hour = hour
        self.day = day
        self.weekday = weekday
        self.month = month
    }

    init(plistDictionary dict: [String: Any]) {
        self.init(
            minute: dict["Minute"] as? Int,
            hour: dict["Hour"] as? Int,
            day: dict["Day"] as? Int,
            weekday: dict["Weekday"] as? Int,
            month: dict["Month"] as? Int
        )
    }

    /// Components for `Calendar.nextDate`. Foundation weekdays are 1 = Sunday ... 7 = Saturday.
    var dateComponents: DateComponents {
        DateComponents(
            month: month,
            day: day,
            hour: hour,
            minute: minute ?? 0,
            second: 0,
            weekday: weekday.map { $0 % 7 + 1 }
        )
    }

    var description: String { description(locale: .current) }

    /// Human-readable schedule, e.g. "Daily at 03:00" or "Sundays at 09:30"
    func description(locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale

        let time: String
        switch (hour, minute) {
        case let (hour?, minute):
            time = String(format: "%02d:%02d", hour, minute ?? 0)
        case let (nil, minute?):
            time = String(format: "every hour at :%02d", minute)
        case (nil, nil):
            time = "every minute"
        }

        var parts: [String] = []
        if let weekday {
            parts.append("\(calendar.weekdaySymbols[weekday % 7])s")
        }
        if let day {
            parts.append("day \(day)")
        }
        if let month {
            parts.append(calendar.monthSymbols[(month - 1) % 12])
        }
        if parts.isEmpty, hour != nil {
            parts.append("Daily")
        }
        return parts.isEmpty ? time.prefix(1).uppercased() + time.dropFirst() : "\(parts.joined(separator: ", ")) at \(time)"
    }
}

/// The LaunchAgent's schedule and the arguments it runs the script with.
private let gateFlag = "--scheduled-gate"

struct Schedule: Sendable, Equatable {
    /// The schedule as the user sees it ("daily at 08:00"). For a gated plist these come from
    /// the `--scheduled-gate` argument, not from `StartCalendarInterval`, which then only says
    /// when launchd wakes the script (every half hour).
    let intervals: [CalendarInterval]
    /// Script flags from ProgramArguments, e.g. `--yes --verbose`, without the gate
    let scriptArguments: [String]
    /// True when the plist starts the script every half hour and the script applies the
    /// schedule in its own time zone (`--scheduled-gate`). False for plists from before app 1.10.
    var isGated = false

    var description: String { description(locale: .current) }

    func description(locale: Locale) -> String {
        intervals.isEmpty ? "Not scheduled" : intervals.map { $0.description(locale: locale) }.joined(separator: "; ")
    }

    func nextRun(after date: Date, calendar: Calendar = .current) -> Date? {
        intervals
            .compactMap { calendar.nextDate(after: date, matching: $0.dateComponents, matchingPolicy: .nextTime) }
            .min()
    }

    /// The next run when the schedule's times are in `timeZone` (the instant, shown in any zone)
    func nextRun(after date: Date, in timeZone: TimeZone) -> Date? {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        return nextRun(after: date, calendar: calendar)
    }

    /// `daily@08:00`, `weekly@08:00@0,3` or `monthly@08:00@15` as the intervals it means
    static func intervals(forGate gate: String) -> [CalendarInterval]? {
        let parts = gate.split(separator: "@", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2 else { return nil }
        let time = parts[1].split(separator: ":").compactMap { Int($0) }
        guard time.count == 2 else { return nil }
        let (hour, minute) = (time[0], time[1])
        switch (parts[0], parts.count) {
        case ("daily", 2):
            return [CalendarInterval(minute: minute, hour: hour)]
        case ("weekly", 3):
            let days = parts[2].split(separator: ",").compactMap { Int($0) }
            return days.isEmpty ? nil : days.map { CalendarInterval(minute: minute, hour: hour, weekday: $0) }
        case ("monthly", 3):
            return Int(parts[2]).map { [CalendarInterval(minute: minute, hour: hour, day: $0)] }
        default:
            return nil
        }
    }

    /// Parses a LaunchAgent plist. `StartCalendarInterval` may be one dictionary or an array of them.
    static func parse(plistData: Data) throws -> Schedule {
        guard let plist = try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
            throw CocoaError(.propertyListReadCorrupt)
        }

        var intervals: [CalendarInterval]
        switch plist["StartCalendarInterval"] {
        case let dict as [String: Any]:
            intervals = [CalendarInterval(plistDictionary: dict)]
        case let array as [[String: Any]]:
            intervals = array.map(CalendarInterval.init(plistDictionary:))
        default:
            intervals = []
        }

        // ProgramArguments is [<launcher or /bin/bash>, "<script path>", flags...]; keep only the flags
        let arguments = plist["ProgramArguments"] as? [String] ?? []
        var flags = Array(arguments.drop { !$0.hasPrefix("-") })

        // The gate and its value are not a flag the user chose; they carry the schedule itself
        var isGated = false
        if let index = flags.firstIndex(of: gateFlag), index + 1 < flags.count,
           let gated = Schedule.intervals(forGate: flags[index + 1]) {
            intervals = gated
            isGated = true
            flags.removeSubrange(index...index + 1)
        }
        return Schedule(intervals: intervals, scriptArguments: flags, isGated: isGated)
    }
}
