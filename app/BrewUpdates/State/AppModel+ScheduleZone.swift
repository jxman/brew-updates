import Foundation
import os

// The time zone the schedule's "8:00 AM" is in, and the question the app asks when the Mac
// ends up in a different one.
//
// The schedule defaults to the zone the Mac was in at setup (your home zone). When you travel
// the updates keep running at 8 AM at home, 5 AM here. The app notices the change and asks
// whether to run at 8 AM here instead, or keep the schedule as it is.
extension AppModel {
    private static let log = Logger(subsystem: AppPaths.appBundleIdentifier, category: "schedulezone")
    /// UserDefaults: the Mac zone the user already answered the question for
    private static let answeredKey = "timeZoneAnsweredFor"
    /// UserDefaults: whether to ask at all (on unless turned off in Settings > Schedule)
    static let askOnTimeZoneChangeKey = "askOnTimeZoneChange"

    var scheduleTimeZone: ScheduleTimeZone { config.scheduleTimeZone }

    /// The zone the schedule's time of day is in right now
    var scheduleTimeZoneResolved: TimeZone { scheduleTimeZone.resolved() }

    var asksOnTimeZoneChange: Bool {
        get { UserDefaults.standard.object(forKey: Self.askOnTimeZoneChangeKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.askOnTimeZoneChangeKey) }
    }

    func saveSchedule(_ draft: ScheduleDraft, zone: ScheduleTimeZone, asksOnChange: Bool) async throws {
        // Reloading the LaunchAgent stops a scheduled run that is in progress
        guard runningPID == nil else { throw LaunchAgentError.runInProgress }
        // The zone first: the script reads it from the config on every half-hourly wake
        if zone != scheduleTimeZone {
            try await saveConfig([(key: ScheduleTimeZone.configKey, value: zone.configValue)])
        }
        asksOnTimeZoneChange = asksOnChange
        // Before the save replaces `schedule`. A later time today than the run that already
        // happened should still fire today, so the script's once-a-day marker is cleared
        let reopen = draft.schedule.reopensToday(
            replacing: schedule, now: .now, timeZone: zone.resolved(), lastRunDay: scheduleMarkerDay
        )
        try await LaunchAgentService(paths: paths).save(draft, isLoaded: isLaunchAgentLoaded == true)
        if reopen {
            try? FileManager.default.removeItem(at: paths.scheduleMarkerFile)
            loadScheduleStatus()
        }
        await reloadSettings()
    }

    /// Writes the zone for a Mac that has a schedule but no `SCHEDULE_TIMEZONE` yet (an upgrade
    /// from before 1.10): the zone it is in now, so nothing changes until you travel.
    func pinScheduleTimeZoneIfUnset() async throws {
        guard FileManager.default.fileExists(atPath: paths.launchAgentPlist.path) else { return }
        let text = (try? String(contentsOf: paths.configFile, encoding: .utf8)) ?? ""
        guard BrewConfig.parse(text).values[ScheduleTimeZone.configKey] == nil else { return }
        try await saveConfig([(key: ScheduleTimeZone.configKey, value: ScheduleTimeZone.fixedToMac().configValue)])
    }

    /// Starts watching for the Mac's time zone to change. The observer lives as long as the app.
    func observeScheduleZone() {
        // `queue: .main` runs the closure on the main thread; the Task hops to the main actor
        // formally, which Swift 6 needs to touch AppModel
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in await self?.evaluateScheduleZone() }
        }
    }

    /// Decides whether to ask about the Mac's time zone, and posts a notification the first
    /// time. Cheap, so it also runs at launch and whenever settings are reloaded.
    func evaluateScheduleZone() async {
        // `autoupdatingCurrent` always follows the system; `current` is cached at launch
        let mac = TimeZone.autoupdatingCurrent
        let defaults = UserDefaults.standard
        let change = TimeZoneChange.detect(
            setting: scheduleTimeZone,
            mac: mac,
            answeredFor: defaults.string(forKey: Self.answeredKey),
            askEnabled: asksOnTimeZoneChange
        )
        // Back in the schedule's zone (or following the Mac): a later trip to the same place asks again
        let isBack = scheduleTimeZone == .followMac || mac.secondsFromGMT() == scheduleTimeZoneResolved.secondsFromGMT()
        if change == nil, isBack {
            defaults.removeObject(forKey: Self.answeredKey)
        }
        let isNew = change != nil && timeZoneChange == nil
        timeZoneChange = change
        if isNew, let change, let draft = schedule.map(ScheduleDraft.init(schedule:)) {
            let times = change.times(hour: draft.hour, minute: draft.minute)
            let zoneName = TimeZoneChange.name(of: change.schedule)
            await notifications.postTimeZoneNotice(
                title: "You're in \(TimeZoneChange.name(of: change.mac))",
                body: "Updates run at \(times.scheduled) \(zoneName) (\(times.here) here). Open Brew Updates to change that."
            )
        }
    }

    /// "Run at 8:00 AM here": the schedule moves to the Mac's current zone.
    func moveScheduleToThisMac() async {
        do {
            try await saveConfig([(key: ScheduleTimeZone.configKey, value: ScheduleTimeZone.fixedToMac().configValue)])
            Self.log.info("Schedule time zone moved to \(TimeZone.autoupdatingCurrent.identifier, privacy: .public)")
        } catch {
            actionError = error.localizedDescription
        }
        UserDefaults.standard.removeObject(forKey: Self.answeredKey)
        await evaluateScheduleZone()
    }

    /// "Always follow this Mac": the schedule uses whatever zone the Mac is in, so nothing is asked again.
    func followThisMacAlways() async {
        do {
            try await saveConfig([(key: ScheduleTimeZone.configKey, value: ScheduleTimeZone.followMac.configValue)])
            Self.log.info("Schedule now follows the Mac's time zone")
        } catch {
            actionError = error.localizedDescription
        }
        UserDefaults.standard.removeObject(forKey: Self.answeredKey)
        await evaluateScheduleZone()
    }

    /// "Keep": the schedule stays in its zone, and this Mac zone isn't asked about again.
    func keepScheduleTimeZone() async {
        UserDefaults.standard.set(TimeZone.autoupdatingCurrent.identifier, forKey: Self.answeredKey)
        await evaluateScheduleZone()
    }
}
