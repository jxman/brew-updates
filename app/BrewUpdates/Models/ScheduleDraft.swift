import Foundation

/// An editable copy of the LaunchAgent schedule, limited to the shapes the Settings window
/// offers: daily, weekly on chosen days, or monthly on one day, always at one time.
struct ScheduleDraft: Sendable, Equatable {
    enum Frequency: String, CaseIterable, Identifiable, Sendable {
        case daily
        case weekly
        case monthly

        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    var frequency: Frequency = .daily
    var hour = 3
    var minute = 0
    /// launchd weekdays: 0 = Sunday ... 6 = Saturday
    var weekdays: Set<Int> = [0]
    var dayOfMonth = 1

    // Flags for the scheduled run. `--yes` is always passed because nobody is there to answer.
    var verbose = false
    var skipCasks = false
    var skipCleanup = false
    var skipSecurityScan = false
    /// Flags the editor doesn't know about, kept as they are
    var otherArguments: [String] = []

    /// False when the plist's schedule has a shape the editor can't show (e.g. several
    /// times a day). Saving replaces it with what the editor shows.
    private(set) var isRepresentable = true

    init() {}

    init(schedule: Schedule) {
        readIntervals(schedule.intervals)
        readArguments(schedule.scriptArguments)
    }

    // MARK: Reading the current schedule

    private mutating func readIntervals(_ intervals: [CalendarInterval]) {
        guard let first = intervals.first, let hour = first.hour else {
            isRepresentable = intervals.isEmpty
            return
        }
        self.hour = hour
        minute = first.minute ?? 0

        let sameTime = intervals.allSatisfy { $0.hour == hour && ($0.minute ?? 0) == minute && $0.month == nil }
        let weekdays = intervals.compactMap(\.weekday)
        if sameTime, intervals.count == 1, first.weekday == nil, first.day == nil {
            frequency = .daily
        } else if sameTime, weekdays.count == intervals.count, intervals.allSatisfy({ $0.day == nil }) {
            frequency = .weekly
            // launchd accepts 7 for Sunday as well as 0
            self.weekdays = Set(weekdays.map { $0 % 7 })
        } else if sameTime, intervals.count == 1, let day = first.day, first.weekday == nil {
            frequency = .monthly
            dayOfMonth = day
        } else {
            isRepresentable = false
        }
    }

    private mutating func readArguments(_ arguments: [String]) {
        for argument in arguments {
            switch argument {
            case "-y", "--yes": break
            case "-v", "--verbose": verbose = true
            case "-s", "--skip-casks": skipCasks = true
            case "-c", "--skip-cleanup": skipCleanup = true
            case "--skip-security-scan": skipSecurityScan = true
            default: otherArguments.append(argument)
            }
        }
    }

    // MARK: Writing

    var intervals: [CalendarInterval] {
        switch frequency {
        case .daily:
            [CalendarInterval(minute: minute, hour: hour)]
        case .weekly:
            weekdays.sorted().map { CalendarInterval(minute: minute, hour: hour, weekday: $0) }
        case .monthly:
            [CalendarInterval(minute: minute, hour: hour, day: dayOfMonth)]
        }
    }

    var scriptArguments: [String] {
        var arguments = ["--yes"]
        if verbose { arguments.append("--verbose") }
        if skipCasks { arguments.append("--skip-casks") }
        if skipCleanup { arguments.append("--skip-cleanup") }
        if skipSecurityScan { arguments.append("--skip-security-scan") }
        return arguments + otherArguments
    }

    var validationError: String? {
        switch frequency {
        case .weekly where weekdays.isEmpty: "Choose at least one day."
        // launchd skips months without the day, so 29-31 would silently miss some months
        case .monthly where !(1...28).contains(dayOfMonth): "Choose a day between 1 and 28."
        default: nil
        }
    }

    var schedule: Schedule { Schedule(intervals: intervals, scriptArguments: scriptArguments, isGated: true) }

    /// "8:00 AM" in the user's locale, for labels
    var timeText: String {
        let date = Calendar.current.date(from: DateComponents(hour: hour, minute: minute)) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    // MARK: What goes into the plist

    /// What `--scheduled-gate` is given: `daily@08:00`, `weekly@08:00@0,3` or `monthly@08:00@15`
    var gate: String {
        let time = String(format: "%02d:%02d", hour, minute)
        switch frequency {
        case .daily: return "daily@\(time)"
        case .weekly: return "weekly@\(time)@\(weekdays.sorted().map(String.init).joined(separator: ","))"
        case .monthly: return "monthly@\(time)@\(dayOfMonth)"
        }
    }

    /// launchd only wakes the script, every half hour (at the chosen minute and 30 minutes
    /// later, so zones that differ by half hours still land on the time); the script decides in
    /// the schedule's time zone whether the time has come. Launchd can't do that itself.
    var launchdIntervals: [CalendarInterval] {
        [CalendarInterval(minute: minute), CalendarInterval(minute: (minute + 30) % 60)]
            .sorted { ($0.minute ?? 0) < ($1.minute ?? 0) }
    }

    /// The flags plus the gate, as they appear in `ProgramArguments`
    var launchdArguments: [String] { scriptArguments + ["--scheduled-gate", gate] }

    /// The plist with this schedule and these flags, every other key unchanged.
    /// `ProgramArguments` keeps everything before the first flag (`/bin/bash`, script path).
    func updatedPlist(_ data: Data) throws -> Data {
        guard var plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        let dictionaries = launchdIntervals.map(\.plistDictionary)
        plist["StartCalendarInterval"] = dictionaries.count == 1 ? dictionaries[0] : dictionaries

        let existing = plist["ProgramArguments"] as? [String] ?? []
        let program = existing.prefix { !$0.hasPrefix("-") }
        guard !program.isEmpty else { throw CocoaError(.propertyListReadCorrupt) }
        plist["ProgramArguments"] = Array(program) + launchdArguments

        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }
}

extension CalendarInterval {
    var plistDictionary: [String: Int] {
        var dict: [String: Int] = [:]
        dict["Minute"] = minute
        dict["Hour"] = hour
        dict["Day"] = day
        dict["Weekday"] = weekday
        dict["Month"] = month
        return dict
    }
}
