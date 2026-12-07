import Foundation

// What the script says about scheduled runs that haven't happened: waiting for the network or a
// full wake (`ScheduleWait`), and updates that have stopped altogether (`UpdateOverdue`).
extension AppModel {
    /// UserDefaults: whether to notify when updates stop happening (on unless turned off in Settings > Schedule)
    static let notifyWhenOverdueKey = "notifyWhenOverdue"
    /// UserDefaults: the last update the overdue notification was shown for, so it appears once
    /// per gap rather than every hour
    private static let overdueNotifiedForKey = "overdueNotifiedFor"

    var notifiesWhenOverdue: Bool {
        get { UserDefaults.standard.object(forKey: Self.notifyWhenOverdueKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.notifyWhenOverdueKey) }
    }

    /// When the newest real update (not a check or dry run) finished. A run with some failed
    /// packages counts: the schedule did its job, the packages are another matter.
    var lastUpdateFinished: Date? {
        runs.lazy.compactMap(\.summary).first { !$0.dryRun && ($0.runStatus == .success || $0.runStatus == .partial) }?.finishedAt
    }

    /// The wait to show: not while a run is going, and not once an update has run since it began
    /// (e.g. you pressed Update All)
    var visibleScheduleWait: ScheduleWait? {
        guard let wait = scheduleWait, !isRunInProgress, isLaunchAgentLoaded != false,
              wait.isCurrent(now: .now, timeZone: scheduleTimeZoneResolved) else { return nil }
        if let last = lastUpdateFinished, last > wait.since { return nil }
        return wait
    }

    var overdueUpdate: UpdateOverdue? {
        guard isLaunchAgentLoaded != false, !isRunInProgress else { return nil }
        return UpdateOverdue.evaluate(
            lastUpdate: lastUpdateFinished,
            schedule: schedule,
            now: .now,
            timeZone: scheduleTimeZoneResolved
        )
    }

    func loadScheduleStatus() {
        let text = try? String(contentsOf: paths.scheduleWaitingFile, encoding: .utf8)
        scheduleWait = text.flatMap(ScheduleWait.parse)
        let marker = try? String(contentsOf: paths.scheduleMarkerFile, encoding: .utf8)
        scheduleMarkerDay = marker?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// When the next scheduled run will start, as of `date`: the schedule's next time, unless the
    /// script already ran today (it runs once a day) or is due and only waiting for its next start
    func nextScheduledRun(after date: Date = .now) -> Date? {
        guard isLaunchAgentLoaded != false else { return nil }
        return schedule?.nextRun(after: date, in: scheduleTimeZoneResolved, lastRunDay: scheduleMarkerDay)
    }

    /// Shows the notification the first time updates are overdue, and not again until an update
    /// has run and they fall behind again.
    func notifyIfOverdue() async {
        guard let overdue = overdueUpdate else { return }
        guard notifiesWhenOverdue else { return }
        let defaults = UserDefaults.standard
        let marker = overdue.lastUpdate.timeIntervalSince1970
        guard defaults.object(forKey: Self.overdueNotifiedForKey) as? Double != marker else { return }
        defaults.set(marker, forKey: Self.overdueNotifiedForKey)
        await notifications.postOverdueNotice(title: overdue.title, body: overdue.body(now: .now))
    }
}
