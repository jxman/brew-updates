import SwiftUI

/// The Repeat / On / At rows and a preview of the next run, for editing a `ScheduleDraft`.
/// Used by Settings > Schedule and the first-run setup sheet; put it inside a Form `Section`.
struct ScheduleFields: View {
    /// `@Binding` edits the parent's draft directly, so the parent sees every change
    @Binding var draft: ScheduleDraft
    /// The time zone "At" is in, saved to `SCHEDULE_TIMEZONE` in the config file
    @Binding var zone: ScheduleTimeZone
    /// Whether to ask when the Mac moves to another time zone
    @Binding var asksOnChange: Bool

    var body: some View {
        Picker("Repeat", selection: $draft.frequency) {
            ForEach(ScheduleDraft.Frequency.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)

        switch draft.frequency {
        case .daily:
            EmptyView()
        case .weekly:
            LabeledContent("On") {
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { weekday in
                        Toggle(Calendar.current.shortWeekdaySymbols[weekday], isOn: weekdayBinding(weekday))
                            .toggleStyle(.button)
                    }
                }
            }
        case .monthly:
            Stepper("On day \(draft.dayOfMonth) of the month", value: $draft.dayOfMonth, in: 1...28)
        }

        DatePicker("At", selection: timeBinding, displayedComponents: .hourAndMinute)

        timeZoneRows

        if let next = draft.schedule.nextRun(after: .now, in: resolvedZone) {
            LabeledContent("Next run would be", value: nextRunText(next))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Time zone

    private var resolvedZone: TimeZone { zone.resolved() }

    /// "Follow this Mac" or a fixed zone. The tag is the config value, so one Picker covers both.
    private var zoneChoice: Binding<String> {
        Binding(
            get: { zone.configValue },
            set: { zone = ScheduleTimeZone(configValue: $0) }
        )
    }

    /// Every zone macOS knows, with the Mac's own and the current choice always present
    private var zoneIdentifiers: [String] {
        var identifiers = Set(TimeZone.knownTimeZoneIdentifiers)
        identifiers.insert(TimeZone.autoupdatingCurrent.identifier)
        if case .fixed(let current) = zone { identifiers.insert(current) }
        return identifiers.sorted()
    }

    @ViewBuilder
    private var timeZoneRows: some View {
        Picker("Time zone", selection: zoneChoice) {
            Text("Follow this Mac (\(TimeZoneChange.name(of: .autoupdatingCurrent)))")
                .tag(ScheduleTimeZone.followMacValue)
            Divider()
            ForEach(zoneIdentifiers, id: \.self) { identifier in
                Text(zoneTitle(identifier)).tag(identifier)
            }
        }
        if case .fixed = zone {
            Toggle("Ask me when this Mac changes time zone", isOn: $asksOnChange)
        }
        if let note = zoneNote {
            Text(note).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func zoneTitle(_ identifier: String) -> String {
        guard let timeZone = TimeZone(identifier: identifier) else { return identifier }
        return "\(identifier.replacingOccurrences(of: "_", with: " ")) (\(TimeZoneChange.name(of: timeZone)))"
    }

    /// When the schedule's zone differs from the Mac's: what the time is on this Mac's clock
    private var zoneNote: String? {
        let mac = TimeZone.autoupdatingCurrent
        guard case .fixed = zone, resolvedZone.secondsFromGMT() != mac.secondsFromGMT() else { return nil }
        let change = TimeZoneChange(schedule: resolvedZone, mac: mac)
        let times = change.times(hour: draft.hour, minute: draft.minute)
        return "\(times.scheduled) \(TimeZoneChange.name(of: resolvedZone)) is \(times.here) on this Mac."
    }

    /// The run in the schedule's zone, so "8:00 AM" reads as 8:00 AM, with the zone when it isn't the Mac's
    private func nextRunText(_ next: Date) -> String {
        let style = Date.FormatStyle(date: .complete, time: .shortened, timeZone: resolvedZone)
        let text = next.formatted(style)
        guard resolvedZone.secondsFromGMT(for: next) != TimeZone.autoupdatingCurrent.secondsFromGMT(for: next) else { return text }
        return "\(text) \(resolvedZone.abbreviation(for: next) ?? resolvedZone.identifier)"
    }

    // A custom `Binding(get:set:)` adapts a value to what a control expects: here a
    // DatePicker that edits a Date, and toggles that edit membership of a Set.

    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(from: DateComponents(hour: draft.hour, minute: draft.minute)) ?? .now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                draft.hour = parts.hour ?? draft.hour
                draft.minute = parts.minute ?? draft.minute
            }
        )
    }

    private func weekdayBinding(_ weekday: Int) -> Binding<Bool> {
        Binding(
            get: { draft.weekdays.contains(weekday) },
            set: { isOn in
                if isOn { draft.weekdays.insert(weekday) } else { draft.weekdays.remove(weekday) }
            }
        )
    }
}
