import Foundation

/// Why a due scheduled run hasn't started yet, read from `~/.brew_logs/.schedule-waiting`
/// (written by the script's `mark_schedule_waiting`: `<epoch seconds> <reason>`).
///
/// The script waits instead of failing when the network is unreachable or, on battery, the Mac
/// is only awake in the background. This is the app's view of that, for the Dashboard.
struct ScheduleWait: Equatable, Sendable {
    enum Reason: String, Sendable {
        case network
        case backgroundWake = "background-wake"
    }

    /// When the first start that had to wait did so
    let since: Date
    let reason: Reason

    /// nil for a missing, empty or unfamiliar file, so a newer script's new reason is ignored
    /// rather than shown wrongly. The script's third word, the day the wait is for, isn't needed:
    /// `isCurrent` works it out from `since`.
    static func parse(_ text: String) -> ScheduleWait? {
        let parts = text.split(whereSeparator: \.isWhitespace)
        guard parts.count == 2 || parts.count == 3,
              let seconds = TimeInterval(parts[0]),
              let reason = Reason(rawValue: String(parts[1])) else {
            return nil
        }
        return ScheduleWait(since: Date(timeIntervalSince1970: seconds), reason: reason)
    }

    /// A wait belongs to the day it began: a run due yesterday that never got to start isn't
    /// made up the next day (the script runs once a day), so the wait is over
    func isCurrent(now: Date, timeZone: TimeZone) -> Bool {
        Schedule.dayStamp(since, in: timeZone) == Schedule.dayStamp(now, in: timeZone)
    }

    var title: String {
        switch reason {
        case .network: "Waiting for the network"
        case .backgroundWake: "Waiting for the Mac to wake fully"
        }
    }

    /// What the wait means and when it ends, for the line under the title
    var detail: String {
        switch reason {
        case .network: "The update starts once GitHub and Homebrew can be reached."
        case .backgroundWake: "On battery, the update waits until the Mac is awake and in use."
        }
    }
}
