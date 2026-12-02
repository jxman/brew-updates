import SwiftUI

/// The main window: a sidebar of sections and the selected section's screen.
struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // `@Bindable` lets us create two-way bindings (`$model.selectedSection`) to an
        // `@Observable` object that came from the environment
        @Bindable var model = model

        NavigationSplitView {
            List(AppModel.Section.allCases, selection: $model.selectedSection) { section in
                Label(section.title, systemImage: section.systemImage)
                    .badge(badgeCount(for: section))
                    .tag(section)
            }
            // `safeAreaInset` pins the footer below the list; the list scrolls above it
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SidebarFooter()
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            VStack(spacing: 0) {
                if let error = model.installationError {
                    InstallationBanner(message: error)
                } else if model.isScriptOutdated {
                    InstallationBanner(message: outdatedMessage)
                } else if model.isHomebrewMissing {
                    InstallationBanner(
                        message: "Homebrew isn't installed, so updates can't run. Install it, then click Refresh.",
                        link: ("Get Homebrew at brew.sh", URL(string: "https://brew.sh")!)
                    )
                }
                if let change = model.timeZoneChange {
                    TimeZoneBanner(change: change)
                }
                if model.appManagementNotice {
                    AppManagementBanner()
                }
                detail(for: model.selectedSection ?? .dashboard)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            // A group so Check for Updates and Update All sit side by side as separate buttons
            if model.isRunInProgress && model.liveRun?.isActive != true {
                // Started elsewhere (the LaunchAgent or Terminal); the app can only watch it.
                // It's a status, not a button, so it shouldn't sit in a glass capsule, which
                // macOS 26 would otherwise share with the Refresh button next to it
                if #available(macOS 26, *) {
                    ToolbarItem { RunningStatus() }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem { RunningStatus() }
                }
            } else {
                ToolbarItemGroup {
                    RunControl()
                }
            }
            ToolbarItem {
                Button {
                    Task { await model.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Reload runs, packages and settings (⌘R)")
            }
        }
        // `.task` runs async work when the view appears and cancels it if the view goes away
        .task { await model.start() }
        // First-run setup. A sheet is attached to this window and blocks it until closed
        .sheet(isPresented: Binding(
            get: { model.setupMode != nil },
            set: { if !$0 { model.setupMode = nil } }
        )) {
            SetupView()
                .environment(model)
        }
        // `brewupdates://` links, e.g. from clicking one of the app's notifications
        .onOpenURL { url in
            if let link = AppLink(url: url) {
                model.open(link)
            }
        }
        // `presenting:` hands the pending action to the dialog's buttons and message. Setting
        // `isPresented` to false (any button does this) clears it again.
        .confirmationDialog(
            model.pendingAction?.title ?? "",
            isPresented: Binding(
                get: { model.pendingAction != nil },
                set: { if !$0 { model.pendingAction = nil } }
            ),
            presenting: model.pendingAction
        ) { action in
            Button(action.title) { model.start(action) }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            Text(confirmationMessage(for: action))
        }
        // Uninstalls are requested from Installed and Doctor, so the dialog lives here
        .confirmationDialog(
            uninstallTitle,
            isPresented: Binding(
                get: { model.pendingUninstall != nil },
                set: { if !$0 { model.pendingUninstall = nil } }
            ),
            presenting: model.pendingUninstall
        ) { plan in
            // `role: .destructive` shows the button in red
            if plan.isBlocked {
                // brew would refuse the selection as it is, so offer only what it will accept
                let expanded = model.uninstallPlanIncludingDependents(plan)
                Button(Self.uninstallButtonTitle(expanded.names), role: .destructive) { model.uninstall(expanded) }
            } else {
                Button(uninstallTitle, role: .destructive) { model.uninstall(plan) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { plan in
            Text(plan.isBlocked ? plan.blockedMessage(expanded: model.uninstallPlanIncludingDependents(plan)) : plan.message)
        }
        .alert(
            "Couldn't change packages",
            isPresented: Binding(
                get: { model.actionError != nil },
                set: { if !$0 { model.actionError = nil } }
            ),
            presenting: model.actionError
        ) { _ in
            Button("OK") {}
        } message: { error in
            Text(error)
        }
    }

    private var uninstallTitle: String {
        guard let plan = model.pendingUninstall else { return "" }
        let names = plan.names
        let subject = names.count == 1 ? names[0] : "\(names.count) Packages"
        return plan.isBlocked ? "Can't Uninstall \(subject) on Its Own" : "Uninstall \(subject)?"
    }

    /// "Uninstall shellcheck and actionlint", or a count when the list is long
    private static func uninstallButtonTitle(_ names: [String]) -> String {
        switch names.count {
        case 1: "Uninstall \(names[0])"
        case 2: "Uninstall \(names[0]) and \(names[1])"
        default: "Uninstall All \(names.count) Packages"
        }
    }

    private func confirmationMessage(for action: ScriptAction) -> String {
        let steps = "The run also backs up your Brewfile and runs brew doctor, the security scan and cleanup, "
            + "just like the scheduled run."
        switch action {
        case .update:
            let count = model.upgradablePackages.count
            return "Updates Homebrew and upgrades all outdated packages (\(count) right now), "
                + "skipping pinned and excluded ones. " + steps
        case .upgrade(let packages):
            return "Updates Homebrew and upgrades \(packages.joined(separator: ", ")). " + steps
        case .check:
            return "Updates Homebrew's package index and shows what would be upgraded, "
                + "without upgrading anything."
        }
    }

    /// `@ViewBuilder` lets a function return different view types from a switch
    @ViewBuilder
    private func detail(for section: AppModel.Section) -> some View {
        switch section {
        case .dashboard: DashboardView()
        case .installed: InstalledView()
        case .runs: RunsView()
        case .security: SecurityView()
        case .doctor: DoctorView()
        case .backups: BackupsView()
        }
    }

    private var outdatedMessage: String {
        if let version = model.scriptVersion {
            "The installed script is v\(version); the app needs v\(SystemStatus.minimumScriptVersion) or newer. Reinstall Brew Updates."
        } else {
            "The update script is missing from \(model.paths.deployedScript.path). Quit and reopen Brew Updates to reinstall it."
        }
    }

    private func badgeCount(for section: AppModel.Section) -> Int {
        switch section {
        case .installed: model.outdatedPackages.count
        case .doctor: model.doctorIssues.count { $0.importance != .informational }
        default: 0
        }
    }
}

/// Shown in the toolbar while a run started outside the app (scheduled or Terminal) is going.
private struct RunningStatus: View {
    var body: some View {
        HStack(spacing: 6) {
            // A small spinner says "in progress" more clearly than a static icon
            ProgressView()
                .controlSize(.small)
            Text("Update running")
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .help("A scheduled or Terminal run is in progress. The app updates when it finishes.")
    }
}

/// Toolbar controls: Check for Updates and Update All side by side, or Stop while the app's run is active.
/// The keyboard shortcuts live in the Run menu (`RunMenuItems`), so they aren't repeated here.
private struct RunControl: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let live = model.liveRun, live.isActive {
            Button {
                model.stopLiveRun()
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .labelStyle(.titleAndIcon)
            .help("Stop the running update (⌘.)")
        } else {
            // Toolbars show icons only by default; `.titleAndIcon` keeps the words visible
            Button {
                model.request(.check)
            } label: {
                Label(ScriptAction.check.title, systemImage: ScriptAction.check.systemImage)
            }
            .labelStyle(.titleAndIcon)
            .disabled(!model.canStartRun)
            .help("Fetch the latest package versions and see what would be upgraded, scan for "
                + "vulnerabilities and run brew doctor, without upgrading anything (⇧⌘U)")

            Button {
                model.request(.update)
            } label: {
                Label(updateTitle, systemImage: ScriptAction.update.systemImage)
            }
            .labelStyle(.titleAndIcon)
            // The accent-coloured style marks the button that changes things
            .buttonStyle(.borderedProminent)
            .disabled(!model.canStartRun)
            .help("Upgrade all outdated packages, after asking (⌘U)")
        }
    }

    /// "Update All · 2" when there's something to upgrade
    private var updateTitle: String {
        let count = model.upgradablePackages.count
        return count > 0 ? "\(ScriptAction.update.title) · \(count)" : ScriptAction.update.title
    }
}

/// Shown when the app couldn't install its script or move the LaunchAgent over, or the
/// installed script is too old to write run summaries.
private struct InstallationBanner: View {
    let message: String
    /// An optional link at the trailing edge, e.g. to brew.sh
    var link: (title: String, url: URL)?

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
            Spacer()
            if let link {
                // `Link` opens the URL in the default browser
                Link(link.title, destination: link.url)
            }
        }
        .font(.callout)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.12))
    }
}

/// The Mac is in another time zone than the schedule: run at the same time of day here, or
/// keep the schedule where it is.
private struct TimeZoneBanner: View {
    @Environment(AppModel.self) private var model
    let change: TimeZoneChange

    private var message: String {
        guard let schedule = model.schedule else { return "This Mac's time zone changed." }
        let draft = ScheduleDraft(schedule: schedule)
        let times = change.times(hour: draft.hour, minute: draft.minute)
        return "You're in \(TimeZoneChange.name(of: change.mac)). Updates run at \(times.scheduled) "
            + "\(TimeZoneChange.name(of: change.schedule)), which is \(times.here) here."
    }

    var body: some View {
        HStack {
            Image(systemName: "globe")
                .foregroundStyle(.blue)
            Text(message)
            Spacer()
            Button("Run at \(model.schedule.map { ScheduleDraft(schedule: $0).timeText } ?? "that time") here") {
                Task { await model.moveScheduleToThisMac() }
            }
            Button("Always follow this Mac") {
                Task { await model.followThisMacAlways() }
            }
            Button("Keep \(TimeZoneChange.name(of: change.schedule))") {
                Task { await model.keepScheduleTimeZone() }
            }
        }
        .font(.callout)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.blue.opacity(0.12))
    }
}

/// Explains macOS's "brew-updates-launcher was prevented from modifying apps" message, which
/// looks like an error but doesn't stop upgrades, and how to allow it.
private struct AppManagementBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(.orange)
            Text("macOS said \u{201C}brew-updates-launcher was prevented from modifying apps\u{201D}. "
                + "Updates still ran. To stop the message, allow it in App Management.")
            Spacer()
            Button("Open Settings") { model.openAppManagementSettings() }
            Button("Show in Finder") { model.revealLauncher() }
            Button("Dismiss") { model.dismissAppManagementNotice() }
        }
        .font(.callout)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.12))
    }
}

#Preview {
    ContentView()
        .environment(AppModel())
        .frame(width: 1000, height: 640)
}
