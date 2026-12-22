# Changelog

All notable changes to Brew Updates (the app and its update script) will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [App 1.14.0] - 2026-12-22

### App

- The Installed screen's filters moved from the toolbar into a chip bar above the table, so they no
  longer hide behind the toolbar's `»` menu in a narrow window. Each chip shows a live count
  (All, Outdated, Requested, Dependencies) and Update pending, Pinned, Deprecated and App missing
  appear when something matches. The kind picker (All, Formulae, Casks) is a menu in the same bar
  and the counts follow it
- Dependencies show as plain gray text instead of a pill, so Outdated, Pinned and Deprecated stand
  out; deprecated packages get a pill, and Date Installed shows only the date (time in the tooltip)
- The password dialog used for uninstalls and restores (`brew-askpass.sh`) now refuses to run unless
  sudo started it, so another process can't launch it to read the typed password

## [App 1.13.0] - 2026-12-07

### App

- The Dashboard's Schedule card says when a scheduled update is waiting ("Waiting for the network
  since 8:00 AM") and when updates have stopped altogether ("No update since Dec 1")
- One notification when updates stop happening: three daily runs, or two weekly or monthly ones,
  have passed without an update. It appears once per gap, and Settings > Schedule turns it off
- "Next run" now counts down by itself and knows the script runs once a day: after a run today
  it shows tomorrow, and when a run is due but hasn't started it shows the next half-hourly start
- Saving a changed schedule time that is still ahead today lets the script run again today
  (it clears the once-a-day marker); a time that has already passed waits for tomorrow
- A scheduled run that is about to be retried after losing the network no longer shows a failure
  notification; only the last attempt can

### Script (2.10.0)

- Writes `~/.brew_logs/.schedule-waiting` while a due scheduled run waits, with the reason and
  when the wait began
- Run summaries gain `will_retry`, true for a scheduled run that lost the network and will be
  started again (no notification for it)

## [App 1.12.0] - 2026-12-06

### Script (2.9.0)

- A due scheduled run waits instead of failing: it doesn't start while GitHub or
  formulae.brew.sh is unreachable over HTTPS (which also catches Wi-Fi sign-in pages), or
  during a background wake on battery. The reason is noted in `~/.brew_logs/schedule-wait.log`
- If `brew update` fails and the network is gone, the run exits 2 (network) instead of 4, and
  a scheduled run is retried later, up to 3 times a day
- The network check tests HTTPS instead of pinging github.com

## [App 1.11.0] - 2026-12-03

### App

- **Buy Me a Coffee** link at the bottom of Settings > About

### Script (2.8.2)

- The check for unused dependencies no longer pipes into `grep -q`, which under `pipefail`
  could occasionally report no match when there was one (ShellCheck SC2337)

## [App 1.10.2] - 2026-12-03

### Script (2.8.1)

- Checks and dry runs no longer take a Brewfile backup. They change no packages, and their
  backups were rotating out the ones taken around real upgrades
- `--check` skips the cleanup preview (`cleanup.status` is `skipped`); `--dry-run` keeps it
- Grype scans once per run and writes the table and JSON reports from that scan, instead of
  scanning twice
- A dry run no longer says a scan after the upgrade will follow, or that cleanup was performed

### App

- The empty Backups screen says backups come from updates and upgrades

## [App 1.10.1] - 2026-12-02

### App

- The time zone banner has a third choice, **Always follow this Mac**, like Outlook's "Always
  Update": the schedule then keeps the same time of day wherever the Mac is, and the banner
  doesn't come back (the same as choosing Follow this Mac in Settings > Schedule)

## [App 1.10.0] - 2026-12-02

### Script

- `SCHEDULE_TIMEZONE` in `~/.brew_update_config` (an IANA name such as `America/New_York`, or
  `local`/unset to follow the Mac) and `--scheduled-gate daily@08:00` (also `weekly@08:00@0,3`,
  `monthly@08:00@15`). The LaunchAgent starts the script every half hour, and the gate lets a
  run through once the scheduled time has come in that zone and none has started there today,
  so a Mac that was asleep at 8 AM catches up on waking. Anything else exits silently before
  touching a file. launchd can't do this itself: it fires in the Mac's own zone and keeps the
  zone it saw at login, which is why a scheduled 8 AM ran at 5 AM Pacific after a trip

### App

- **Time zone for the schedule.** Setup and Settings > Schedule pick the zone the time is in,
  defaulting to the zone the Mac is in then (your home zone), or **Follow this Mac**. When the
  Mac ends up in a different zone, a banner and a notification ask whether to **run at 8:00 AM
  here** or **keep** the schedule where it is; the answer is remembered for that zone, and the
  question can be turned off. Existing schedules are converted to the half-hourly form at the
  next launch and pinned to the Mac's current zone. Needs script 2.8.0

## [App 1.9.0] - 2026-11-27

### App

- macOS can show "brew-updates-launcher was prevented from modifying apps on your Mac" when a
  scheduled update replaces an app from another developer. Updates still run, but the message
  looks like an error, so the app now explains it:
  - The setup sheet has an **Allow App Updates** section with buttons to open System Settings >
    Privacy & Security > App Management and to show the launcher in Finder
  - After a scheduled run that upgraded casks, the app reads macOS's log and shows a banner
    with the same buttons when it finds the denial. **Dismiss** hides it for good

## [App 1.8.1] - 2026-11-23

### Changed

- The update script (2.7.2) no longer upgrades the app's own Homebrew cask (`brew-updates`). The
  app updates itself (Check for App Updates), and swapping the bundle under a running app left
  the open window on old code. The run log says "Updates itself" and the run summary lists it
  under `skipped.self_update`. Ask for it by name (`--packages brew-updates`) to upgrade it
  through Homebrew anyway

## [App 1.8.0] - 2026-11-23

### App

- Settings > Uninstall: after uninstalling, **Quit and Move App to Trash** finishes the job when
  the app is in Applications (`AppTrashPlan`, `AppUninstaller.trashApp`). A copy installed with
  Homebrew shows `brew uninstall --cask brew-updates` instead, because trashing it by hand leaves
  Homebrew's record and a later `brew install --cask` fails. Debug builds, translocated copies and
  the disk image are never touched

### Development

- `scripts/ship-app.sh <version>` runs a whole app release (version, tests, CHANGELOG, build, tag,
  GitHub release, cask) with a `--dry-run` that changes nothing

### Distribution

- **Homebrew cask**: `brew install --cask jxman/tap/brew-updates` from the new
  [jxman/homebrew-tap](https://github.com/jxman/homebrew-tap). `scripts/update-cask.sh` points it
  at each new release

## [App 1.7.1] - 2026-11-20

The first version delivered by the app's own updater. Bundles script 2.7.1.

#### Changed
- The update script (2.7.1), `setup.sh`, `uninstall.sh` and the sample config now call
  themselves Brew Updates, like the app and the GitHub repository (`jxman/brew-updates`).
  Only their messages changed: nothing that runs, and no settings

### Development

- Two Swift 6 concurrency warnings in `AppUpdater`: Sparkle already marks its delegate
  main-thread-only, so the `@preconcurrency` conformance was dropped, and the
  `canCheckForUpdates` observer reads the updater inside `MainActor.assumeIsolated`

## [App 1.7.0] - 2026-11-20

The app now updates itself. Bundles script 2.7.0.

### SwiftUI App

#### Added
- **In-app updates** with Sparkle 2.10.1: Brew Updates checks once a day for a new version,
  shows its release notes and installs it on request. **Check for App Updates…** is in the
  app menu and the menu bar menu. Every update is signed (EdDSA) and notarized, and brings its own
  update script, so scheduled runs use it from the next launch. A run started from the app
  holds the relaunch until it finishes
- Settings > **About**: app and script versions, automatic checks on or off, optional
  background download and install, and Check Now

### Development

- `AppUpdater` wraps Sparkle's standard updater; off in Debug builds and before the app is
  moved to Applications
- `scripts/release.sh` also writes `dist/appcast.xml`, the signed update feed, to upload with
  the DMG to the GitHub release. Signing is shared with `install-app.sh`
  (`scripts/lib/sign-app.sh`) and covers Sparkle's helpers; its XPC services, only needed by
  sandboxed apps, are removed

## [App 1.6.1] - 2026-11-20

Easier to install from the DMG, and a setup sheet that fits without scrolling. Bundles script
2.7.0.

### SwiftUI App

#### Added
- **Move to Applications**: opened from the disk image, a temporary "translocated" copy or
  Downloads, the app shows only a Move to Applications screen and starts nothing else (no
  menu bar icon, no setup). It copies itself to /Applications (an older copy goes to the
  Trash, a running one is quit first) and reopens from there. Setup would otherwise point the
  schedule at a copy that disappears when the image is ejected (`AppLocation`, `AppMover`)

#### Changed
- The DMG's volume is called **Install Brew Updates** and its Applications link **Drag here
  to install (Applications)**, so the window says what to do
- Setup sheet: notifications moved into the When to Update section, a shorter header and a
  compact grype row, so everything including Set Up fits without scrolling

## [App 1.6.0] - 2026-11-20

Standalone distribution, phase 2 (sign, notarize, package): the first release signed with
Developer ID and notarized by Apple, as a DMG. Apple silicon only. Bundles script 2.7.0.

### SwiftUI App

#### Added
- `scripts/release.sh`: Apple silicon Release build, signed with Developer
  ID and the hardened runtime, in a signed DMG that's notarized and stapled, with its SHA-256,
  in `dist/`. Checks the tree is clean, the CHANGELOG has the version and the tag isn't on
  another commit. `--identity "Apple Development" --skip-notarize` tests the pipeline without
  Developer ID. Setup and steps in docs/DEPLOYMENT.md, "Releasing the app"

#### Changed
- Apple silicon only (`ARCHS: arm64` in project.yml): macOS 26 is the last release for Intel
  Macs, so there's no universal build
- Release builds and `install-app.sh` sign with the hardened runtime (needed for
  notarization), so the everyday copy runs the way a release will. Tested on a VM: install
  from the DMG over an existing copy, a scheduled run through the launcher, and the run's
  notification

## [App 1.5.0] - 2026-11-20

Standalone distribution, phase 1 (self-contained app): the app ships the script, moves the
schedule over to it, and sets up a Mac that has no schedule. Bundles script 2.7.0.

### SwiftUI App

#### Added
- One-click **Install grype** in the setup sheet and at the top of the Security screen (while
  grype is missing), with why it's recommended: without it only brew vulns runs, which misses
  libraries bundled inside packages, and the Security trend chart stays empty. It runs
  `brew install grype` holding the run lock and shows a green check once grype is there
- Doctor advice for Homebrew's new warning that `/etc/ssl/cert.pem` trusts compromised root
  CAs: what it means, Apple's notice, and brew doctor's own fix command
- `brew-updates-launcher`, a small signed helper the LaunchAgent now runs instead of
  `/bin/bash` (it just runs `/bin/bash` with the script and flags). macOS links a background job
  to its app only when the job's program is signed by the app's team, so System Settings > Login
  Items listed the schedule as "bash, item from unidentified developer". The app installs the
  launcher next to the script and moves existing LaunchAgents over to it at launch
- Settings > Uninstall: stops and removes the LaunchAgent (both labels) and the app's script
  copy, and optionally the run logs, Brewfile backups and config file. Everything goes to the
  Trash, holding the run lock so it can't stop a scheduled run halfway (`AppUninstaller`).
  Afterwards the tab offers Show App in Finder and Quit; `~/bin/brew-updates.sh` from
  `setup.sh` is left for `scripts/uninstall.sh`
- First-run setup sheet, shown at launch when there's no LaunchAgent (and from the
  Dashboard's Schedule card or Settings > Schedule): checks Homebrew (with a link to brew.sh
  and Check Again), picks the schedule (daily 3 AM by default), turns notifications on or off
  (saved as `ENABLE_NOTIFICATIONS` in `~/.brew_update_config`, asking macOS for permission)
  and offers the optional grype install command. **Set Up** creates and loads the LaunchAgent
  (`LaunchAgentService.install`, `LaunchAgentPlist.make`); **Not Now** stops it opening by
  itself. Launch with `-ShowSetup YES` to try it without changing anything
- The schedule rows are now a shared `ScheduleFields` view used by Settings and setup
- The app bundles `brew-updates.sh` (copied from the repo root at build time) and
  installs it to `~/Library/Application Support/Brew Updates/` at launch when that copy is
  missing or differs (`ScriptInstaller`). Scheduled and app runs use this copy, so the app and
  script always ship as a matched pair. Replacing it is an atomic rename, so a run in progress
  keeps its old file
- At launch, holding the run lock, the app moves a `com.user.brew-update` LaunchAgent to
  `com.jxman.brew-updates`, pointed at the installed script, keeping its schedule, flags and
  on/off state; the old plist is kept as `com.user.brew-update.plist.migrated`. A plist that
  already has the new label but runs another script (e.g. `~/bin`) is pointed at the
  installed one (`LaunchAgentService.adoptExistingAgent`, `LaunchAgentPlist`)
- The plist gets `AssociatedBundleIdentifiers` so Login Items can show the job under the
  app's name instead of "bash"

#### Fixed
- Settings lost its tab icons after being closed once, so there was no way to switch tabs, and
  it reopened on the last tab (e.g. Uninstall). Only each tab's contents are reset on close
  now, the window reopens on Schedule, and the Dashboard's **Edit schedule…** always shows the
  Schedule tab, even when Settings is already open
- At the window's minimum size the Runs screen was cut off on both sides, sidebar included.
  AppKit's split view (`HSplitView`) asked for the panes' natural widths (every pill and log
  line on one row); Runs and Backups now use a plain `HStack` with explicit ideal widths, the
  window only enforces the content's minimum size (`.windowResizability(.contentMinSize)`),
  and the run header and live-run header wrap (`ViewThatFits`, shorter date) instead of
  widening the pane
- A run that upgraded dozens of packages made the window's content taller than the window,
  pushing the sidebar and header out of view. The Upgraded / Would upgrade / Failed lines now
  show a count and at most three lines; the tooltip and the log have the full list
- With no Homebrew, the run buttons (toolbar, menu bar, Dashboard, Installed, Doctor, Backups,
  Runs) are disabled and an orange banner says why, with a brew.sh link. The app also looks
  for `brew` again on every refresh and after Set Up, so installing Homebrew while it's open
  no longer needs a relaunch
- First-run setup no longer hangs on **Set Up** until the notification permission prompt
  is answered (on recent macOS it's an easy-to-miss banner); Settings' Save had the same wait
- The grype install hint said `brew install --cask grype`; grype is a formula, so it's now
  `brew install grype` (app, script, setup.sh and docs)
- Toolbar: while a scheduled or Terminal run was going, "Update running" sat in the same glass
  capsule as the Refresh button, crowding it and clipping its icon. It's now plain status
  text with a small spinner, outside any capsule (`sharedBackgroundVisibility(.hidden)` on
  macOS 26), and Refresh keeps its own

#### Changed
- Help covers this release: first-run setup and the Login Items entry, Install grype,
  Settings > Uninstall (and why dragging the app to the Trash isn't enough), the Homebrew-missing
  banner, and the shortened package lists in Runs
- Settings: after **Save**, the bar shows a green confirmation for a few seconds ("Saved · next
  run Nov 18, 2026 at 8:00 AM" on Schedule, "Saved" on Updates). Before, the only sign was the
  buttons greying out. The window stays open, as Mac Settings windows do
- The orange banner now reports install or migration failures; it no longer tells you to run
  `scripts/setup.sh`
- `LaunchAgentService` takes an injectable `launchctl`; tests use `FakeLaunchctl` and never
  touch the real launchd jobs

### Script 2.7.0

#### Changed
- Renamed `brew-updates.command` to `brew-updates.sh`. The `.command` extension only made
  it double-clickable in Finder; nothing runs it that way now that the app and the
  LaunchAgent call `/bin/bash` with its path. The app repoints the LaunchAgent and then
  deletes its old `brew-updates.command` copy; `setup.sh` repoints a LaunchAgent that runs
  `~/bin/brew-updates.command` and then deletes that file
- LaunchAgent label is now `com.jxman.brew-updates` (matches the app's bundle ID). Runs
  started by the old `com.user.brew-update` label still count as `scheduled`
- `scripts/setup.sh` uses the new label and migrates an old LaunchAgent the same way the app
  does. It still deploys to `~/bin` for command-line use, and warns when the app has taken the
  schedule over
- `scripts/uninstall.sh` removes both labels and the app's script copy, and uses `launchctl
  bootout` instead of the deprecated `unload`
- `examples/com.user.brew-update.plist.sample` renamed to `com.jxman.brew-updates.plist.sample`

## [App 1.4.0] - 2026-11-11

The Installed filter splits into Kind and Status, and clicking the app's icon always opens
its window. Works with script 2.6.0.

### SwiftUI App

#### Changed
- Installed: the single filter is now two pickers that combine, **Kind** (All, Formulae,
  Casks) and **Status** (All, Outdated, Requested). The old one mixed the two, and every cask
  also matched Requested. Formulae + Requested lists what you installed yourself

#### Fixed
- Clicking the Desktop alias, Dock or Finder icon while the app was already running showed no
  window when the script had started the app in the background for a notification (only the
  menu bar could open it). `.defaultLaunchBehavior(.suppressed)` also blocks reopening, so
  `AppDelegate.applicationShouldHandleReopen` now opens the main window itself

#### Added
- `scripts/smoke-reopen.sh` checks this against the installed app: background launch with no
  window, then an icon click that must show the main window. Run it after `install-app.sh`
  when launch, window or menu bar code changes, and before tagging a release

## [App 1.3.0] - 2026-11-03

**Dry Run** becomes **Check for Updates**, which fetches the latest package versions first.
Needs script 2.6.0.

### SwiftUI App

#### Changed
- **Dry Run** is now **Check for Updates** (⇧⌘U, magnifying-glass icon) in the toolbar, Run
  menu and menu bar. It runs the script with `--check`, so it fetches the latest versions
  before listing what's outdated. Runs, Dashboard and notifications say "check" for these
  runs ("Check finished") and keep "dry run" for plain `--dry-run` runs. Needs script 2.6.0
  (`minimumScriptVersion`)
- Source folders: `App/` (entry point, `AppDelegate` in its own file), `State/` (`AppModel` and
  the other `@Observable` models), `Resources/` (asset catalog), and `Views/` grouped into one
  folder per screen plus `Shared/`. Files moved only; no behaviour changes
- Tests: one file per source file it covers, in `Models/` and `Services/` folders that mirror
  the app, with shared fixtures in `Support/` (the empty `Fixtures/` folder is gone). Same
  116 tests
- `RunLock` moved out of `BackupStore.swift` into its own `Services/RunLock.swift`, next to
  its tests; unchanged

## [2.6.0] - 2026-11-03

### Added
- `--check`: a dry run that runs `brew update` first, so the list of pending
  upgrades is current instead of coming from the last scheduled run's package index. Only
  Homebrew and its index change; no installed package is upgraded. The summary records it as
  `options.check`. Plain `--dry-run` is unchanged and still skips `brew update`

### Changed
- `CHANGELOG.md` moved to the repo root and `DEPLOYMENT.md` into `docs/`. The old
  `docs/IMPROVEMENTS.md` backlog (from 2024, almost all shipped) is replaced by the three
  open ideas in the README's Roadmap. `docs/PRE_COMMIT_SETUP.md` lists the SwiftLint,
  markdownlint and shebang hooks
- CI uses `actions/checkout@v7` instead of v4, which ran on the deprecated Node 20
- Dependabot version updates for GitHub Actions (`.github/dependabot.yml`): one weekly PR
  when an action used in the workflows has a new release
- CI ShellCheck step pinned to `ludeeus/action-shellcheck@2.0.0` instead of `@master`, and its
  unsupported `exclude_paths` option (ignored with a warning) removed

## [App 1.2.0] - 2026-11-01

The app shows each run's notification itself, with its own icon. Needs script 2.5.0 for
notifications; everything else still runs with script 2.2.0 or newer.

### SwiftUI App

#### Added
- The app shows each run's notification itself (`UserNotifications`), with its own icon and
  under "Brew Updates" in System Settings → Notifications. It says what happened ("Upgraded 3
  packages", "Dry run finished", "Update failed") and clicking it opens that run. Only runs
  that asked for one (script 2.5.0+) and finished in the last 15 minutes are announced, each
  once. Runs started from the app go straight to Notification Center while the app is in front.
  The app asks for notification permission at launch when notifications are on

#### Changed
- While a run is in progress (scheduled, from Terminal or from the app), its status icon spins
  on the Dashboard, in Recent Runs and in Runs, and the Last Run card counts the elapsed time
  up live ("running for 0:54")

#### Fixed
- Starting the app no longer flashes "No deployed script found" and "Script: not found" while
  it is still loading: the banner waits until the script has been checked. The quick status
  checks (script, schedule, Homebrew, disk) now finish before the doctor logs are read, and
  the Doctor card says "Loading…" instead of "No doctor reports yet" until they are
- README: the architecture diagram includes the deprecation check, `brew vulns` and OSV.dev,
  and reads top to bottom (triggers, script, then state and tools) instead of crossing back up.
  The dependency tables list `brew vulns`, and jq as included with macOS 15+

## [2.5.0] - 2026-11-01

### Changed
- Notifications: one per run, at the end, instead of up to four (the "Starting…" and
  "N packages available" ones are gone). It is sent from the EXIT trap after the summary is
  written, so failed and cancelled runs get one too. When the Brew Updates app is installed,
  the script leaves it to the app, starting the app in the background without its window if
  it isn't running; otherwise it uses `osascript`. The summary records the choice as
  `notifications_enabled` (additive, still schema 1)
- The `osascript` notification passes its text as arguments instead of building AppleScript
  from it, so quotes in a message can't break it
- `setup.sh`'s dependency check says what each scanner tool is for: a missing grype skips only
  the grype scan, `brew vulns` is checked, and jq is listed as needed for `brew vulns`, the
  deprecation check and the detailed grype report (it ships with macOS 15+). The grype line
  shows the version number instead of "Application: grype"

### Removed
- terminal-notifier: the script no longer uses it (macOS doesn't let it show another app's
  icon, and it needed its own notification permission). `setup.sh` no longer checks for it.
  `brew uninstall terminal-notifier` if nothing else uses it

## [App 1.1.0] - 2026-10-30

Adds the second vulnerability scanner (`brew vulns`), deprecation checks and a refreshed
Dashboard. Still runs with script 2.2.0 or newer; the brew vulns and deprecation views need
script 2.4.0, and grype results for dry runs need 2.4.1.

### SwiftUI App

#### Added
- Sidebar footer with the app icon, name, app version and script version; click it for About
- Dashboard: the Security card shows grype and brew vulns side by side, each with what it
  counts. brew vulns is red with Critical or High findings, orange with lesser ones only
- Security: brew vulns results next to grype's, with a **Scanner** picker (Both, Grype, brew
  vulns) and a **Found By** column. A finding both scanners report (same package, matching
  advisory ID or alias) is one row. A note says what the scan covered (formulae checked and
  skipped by brew vulns, or a missing report). The trend chart has a line per scanner, and
  **Scan Now** runs both at once; if one fails, the other's result is still shown
- Security: when a scan has no report from a scanner, the note gives the run's actual reason
  (e.g. "it was a dry run, and dry runs skip grype"). An empty table caused by the severity
  buttons now says how many findings are hidden, with **Show All Severities**
- Security opens on the newest run with grype results, as before. Dry runs (which skip grype)
  now have brew vulns reports, so they're in the scan picker too, labelled
  "dry run, brew vulns only"; without this the screen opened on one and hid the last grype scan
- Security: a run without one scanner's report (dry runs have no grype, runs before 2.4.0 no
  brew vulns) shows that scanner's newest report instead, with a note saying which run it is
  from. The header says how many findings the severity buttons hide
- Doctor: deprecated and disabled formulae and casks come from `brew info` (the installed
  list), with the reason, date and replacement, and replace brew doctor's text-based warning
- Runs: brew vulns status, outdated formulae that had known vulnerabilities before upgrading,
  and deprecated packages. Dashboard: brew vulns count under the grype count
- Settings: **Check formulae against OSV.dev (brew vulns)** (`VULNS_SCAN_ENABLED`)
- Toolbar: separate **Dry Run** and **Update All** buttons with text labels (Update All shows
  how many packages it will upgrade), replacing the icon-only button whose Dry Run was hidden
  behind a small arrow. New **Run** menu with Dry Run (⇧⌘U), Update All… (⌘U) and Stop (⌘.)
- Help window (Help → Brew Updates Help, ⌘?, or Help in the menu bar menu) with a page per
  section plus Getting Started, Settings and Troubleshooting. The Help menu item did nothing
  before because it looked for an Apple Help Book the app doesn't have
- Security: range picker for the trend chart (24 Hours, 7 Days, 30 Days, 1 Year, All),
  defaulting to 7 Days. The chart stays visible with "No scans in this range" when a range is
  empty, and drops the per-run dots once there are more than 60 runs
- Security: "Fix Available" column showing how long a fixed version has been out (e.g. "5 mo"),
  from grype's `fix.available` date, with the exact day on hover. Sortable; reports from older
  grype versions without the date show "—"

#### Changed
- README: "Finding what to clean up or replace" explains how the app surfaces unused,
  leftover, deprecated and vulnerable packages
- README: new screenshots and tour GIF of the current app; app table, security section and
  Known constraints updated (dry-run scans, sidebar footer, Grype false positives)
- Help: Dashboard, Runs, Security, Doctor and Settings pages cover the second scanner, the
  severity filter, deprecations, the new Dashboard layout and the sidebar footer; Troubleshooting
  explains hiding a scanner's false positive with `~/.grype.yaml`
- Dashboard: cards in 3, 2 or 1 columns by window width, so the six cards fill whole rows
  (a wide window used to show 4 + 2). The Doctor count is green when every issue is
  informational ("nothing to fix"), matching the other cards' green/orange/red
- Security: runs without a grype report are labelled "brew vulns only" in the scan picker
  (was "dry run, brew vulns only"; dry runs scan with grype from script 2.4.1), and the note
  for an old dry run says dry runs skipped grype before 2.4.1
- Settings treat `SECURITY_SCAN_ENABLED` as on when it's missing, matching script 2.4.0. The
  severity buttons are labelled **Show in run logs**, since they only change what the logs list
- Work happens directly on `main`: removed the pre-commit `no-commit-to-branch` hook
- Every "install grype" hint now says `brew install --cask grype` (Settings, Help, and
  `setup.sh`, the README and the vulnerability guide); they suggested three different commands

## [2.4.1] - 2026-10-30

### Changed
- Dry runs now run the grype scan too. It only reads the Cellar, and it means every run has
  both scanners' reports, so the app's Security tab no longer shows dry runs with brew vulns
  results only. Dry runs take about 20 seconds longer. `security.status` is no longer `dry_run`
  (older summaries keep it)

## [2.4.0] - 2026-10-29

### Added
- `brew vulns` scan (Homebrew's own OSV.dev scanner) after the grype scan, writing
  `*.vulns.json`. It complements grype: brew vulns matches each formula's source and version,
  while grype finds dependencies bundled inside formulae. Neither replaces the other; brew
  vulns doesn't scan casks or formulae without a supported source URL. On by default
  (`VULNS_SCAN_ENABLED`), needs `jq`, and runs in dry runs too since it is read-only.
  `--skip-security-scan` skips both scans
- Before upgrading, the outdated formulae are checked with brew vulns and the ones with known
  vulnerabilities in the installed version are listed. This is advisory: nothing is held back,
  because a vulnerable installed version is a reason to upgrade and brew vulns can't tell
  whether the new version is affected until it is installed
- Deprecation check: installed formulae and casks that Homebrew has deprecated or disabled,
  from `brew info --json=v2 --installed`, with the reason and replacement
- Run summary: `vulns` and `deprecations` objects and `files.vulns_json` (additive, still
  schema version 1)

### Changed
- `SECURITY_SCAN_ENABLED` defaults to `true` when the config file doesn't set it, matching the
  config `setup.sh` writes. Without grype the scan is still skipped with a warning
- Unfixed vulnerabilities: grype keeps `--only-fixed` (its count stays comparable across runs);
  brew vulns reports findings with no fix yet

### Fixed
- `SECURITY_SCAN_SEVERITY` was only printed ("Severity filter: HIGH,CRITICAL"), never applied.
  It now sets the lowest level shown in the console and log for both scans. Reports and
  `security.vulnerability_count` (Critical/High/Medium with a fix) are unchanged

## [App 1.0.0] - 2026-10-26

First versioned release of the SwiftUI app. App releases are tagged `app-vX.Y.Z`, separately
from the script's own versions below.

### SwiftUI App

#### Added
- App version (1.0.0) on the Dashboard's System card, in the menu bar menu and in About.
  `scripts/install-app.sh` sets the build number to the git commit count; Xcode builds show
  "development build"
- `scripts/install-app.sh` signs with the Apple Development certificate when there is one
  (stable identity, so permissions survive updates), and `--package` makes a signed zip in `dist/`
- Phase 1: native macOS menu bar + window app in `app/` with Dashboard, Installed packages,
  Runs & log viewer, and Security report views, reading `*.summary.json` and watching `~/.brew_logs`
- Phase 2: run the deployed script from the app (Update All, Dry Run, upgrade selected packages)
  with live output, a Stop button that cancels cleanly, and a confirmation before any change
- Phase 2: pin/unpin formulae and add/remove exclusions in `~/.brew_update_config` from the
  Installed view (multi-select and right-click menu)
- Quitting while an update is running asks first and stops the run cleanly
- Phase 3: Settings window (⌘,). The Schedule tab turns scheduled runs on/off and sets
  daily/weekly/monthly timing and run flags, rewriting the LaunchAgent plist (with a backup)
  and reloading it. The Updates tab edits `~/.brew_update_config` (defaults, backup and log
  retention, notifications, security scan, exclusions), rewriting only changed keys
- Phase 4: the menu bar icon warns when the last run failed, the Dock icon shows the update
  count, and the count refreshes after scheduled runs and hourly
- Phase 4: Backups screen comparing each Brewfile backup with what's installed now or with
  the previous backup, and reinstalling missing taps, formulae and casks while holding the
  run lock
- Phase 4: `brewupdates://` links (from notifications or `open`) jump to a run or section
- Doctor screen: parses every run's `*.doctor.log` into issues with a plain-language
  explanation, affected packages/taps, and suggested fixes (the app's own plus the commands
  brew doctor prints, each with a Copy button). Tracks issues across runs (first seen, how
  often, fixed recently), charts the issue count, and has **Check Now** (⇧⌘D) to run
  `brew doctor` read-only and confirm a fix. Sidebar badge and dashboard card show open issues
- Security trend chart spans a fixed 7 days with a label per day, and includes runs from
  before run summaries existed (counted from their `*.security.log` the same way the script does)
- Uninstall formulae and casks from the Installed view (right-click, inspector, or the Delete
  key). It asks first, warns when another installed formula still needs a package, and runs
  `brew uninstall` with live output while holding the run lock
- Installed view checks each cask's app on disk: self-updating casks show the app's real
  version instead of Homebrew's stale record (with "Update pending" if the app is behind),
  and casks whose app was deleted show "App missing"
- Installed inspector shows each formula's dependencies: what it needs, what needs it, and
  (for dependencies) which top-level packages it was installed for, with links to each. Flags
  dependencies nothing needs any more, using the same rule as `brew autoremove`
- Doctor flags installed casks Homebrew can no longer read (e.g. a tap using a removed cask
  DSL), which brew silently leaves out of `brew outdated` and the Installed view, with
  Homebrew's error and a link to the tap for reporting it
- Doctor flags casks whose app is missing (brew doctor doesn't check this), with
  **Clear Record** buttons that run `brew uninstall` for them
- Uninstalls and restores that need the administrator password now ask with the macOS
  password dialog (`Resources/brew-askpass.sh` via `SUDO_ASKPASS`) instead of failing
- Security hides findings for formulae uninstalled since the scan (with a note naming them and
  a "Show them" link), and **Scan Now** (⇧⌘S) runs the script's grype scan on demand
- `scripts/install-app.sh` builds the app (Release) into `/Applications` and adds a Desktop alias
- App icon: a beer mug with an upgrade badge, drawn in `app/Icon/AppIcon.svg` and rendered
  into `Assets.xcassets/AppIcon` by `app/Icon/make-icon.sh` (sips)

#### Fixed
- Runs started from the app, and the app's own `brew` calls, used a shorter PATH than the
  LaunchAgent, so Brewfile backups from app runs left out VS Code extensions

## [2.3.0] - 2026-10-25

### Added
- Clicking a notification opens that run in the Brew Updates app (`brewupdates://run/<RUN_ID>`)
  when the app has recorded its location in `~/.brew_logs/.brew-updates-app`; otherwise it
  still opens the log folder

## [2.2.1] - 2026-10-25

### Fixed
- Runs failed with exit code 141 after the security scan when it found many vulnerabilities:
  piping the report into `head` killed the upstream `grep` with SIGPIPE, and `pipefail` +
  `set -e` aborted the run before cleanup. Scheduled runs had been failing this way
  (38 times in `launchagent.log`). The report is now filtered with `awk`, which reads all input
- A security scan that found no vulnerabilities would have failed the run (exit 1), because
  `grep` exits 1 on no match under `pipefail`. The count now uses `awk` as well

## [2.2.0] - 2026-10-25

### UI Groundwork (Phase 0)

Prepares the CLI to be driven by a SwiftUI app while keeping the scheduled LaunchAgent run
as the source of truth.

### Added
- Machine-readable run summary `brew_update_<RUN_ID>.summary.json`, documented in `docs/run-summary-schema.md`
- Run lock (`~/.brew_logs/.brew-updates.lock/`) so manual and scheduled runs never overlap; exit code `5` when a run is already in progress
- `--packages LIST` to upgrade selected packages only
- `--no-color` flag and `NO_COLOR` environment variable support
- `--version` flag and `SCRIPT_VERSION`
- `BREW_UPDATE_TRIGGER` env var; runs started by the LaunchAgent are recorded as `scheduled`
- SIGINT/SIGTERM handling: cancelled runs release the lock and record `status: cancelled`
- `scripts/setup.sh --reset-launchagent`

### Changed
- Upgrades use explicit package names. Pinned and excluded packages are reported as skipped
- Upgrade results are confirmed by re-checking `brew outdated`, and logs show `name (old) → new`
- All files from a run share one `RUN_ID`
- `scripts/setup.sh` keeps an existing LaunchAgent plist, so the schedule survives re-deploys, and uses `launchctl bootout`/`bootstrap`
- `SKIP_CASKS_BY_DEFAULT` and `CLEANUP_BY_DEFAULT` now take effect

### Removed
- Retired config keys `AUTO_UPGRADE`, `LOG_LEVEL` and `BACKUP_RETENTION_DAYS`, which never had any effect. They are ignored if present

### Fixed
- `EXCLUDED_FORMULAE` / `EXCLUDED_CASKS` were only hidden from the output. `brew upgrade` still upgraded the excluded packages
- Exclusions matched by prefix (excluding `node` also hid `node@20`)
- A failed `brew update` was treated as success: `run_with_retry` always returned 0 and never retried, and `main` exited 0
- Partial upgrade failures were reported with exit code 0
- `.security.json` reports were never deleted by log retention
- Log cleanup ran before the config was loaded, so `LOG_RETENTION_DAYS` was ignored
- Config values with quotes or inline comments (as in the example config) failed validation
- `BREW_UPDATE_TIMEOUT` / `BREW_UPDATE_MAX_RETRIES` crashed the script (they reassigned readonly variables)
- `scripts/setup.sh` reset the schedule to 3:00 AM on every deploy (the template path did not exist)

## [2.1.0] - 2024-11-08

### 🎉 Feature Release - Automation & Notifications

This version adds comprehensive macOS automation support with LaunchAgent integration and an intelligent notification system for background operations.

### Added
- 🔔 **macOS Notification System**
  - Native macOS notifications for update status and completion
  - Clickable notifications that open log folder (via `terminal-notifier`)
  - Fallback to `osascript` for basic notifications
  - Configurable notification sounds for different events
  - Start, update available, success, warning, and up-to-date notifications
  - Environment variable and config file support for enabling notifications

- 🤖 **LaunchAgent Automation Support**
  - Sample plist configuration for automated scheduling (`com.user.brew-update.plist.sample`)
  - Proper PATH and environment variable configuration
  - Dedicated LaunchAgent logging support
  - Documentation for weekly/custom schedules
  - Integration with notification system for unattended operation

- 📦 **Automatic Log Archiving**
  - Configurable log retention with automatic cleanup
  - Default 30-day retention for log files
  - Cleanup runs automatically during each execution
  - Verbose logging of cleanup operations

- 📝 **Project Documentation**
  - Added `CLAUDE.md` for project-specific AI assistant instructions
  - Comprehensive development standards and testing procedures
  - macOS-specific development preferences
  - Code quality and structure guidelines

### Changed
- 🏥 **Doctor Report File Naming**
  - Changed from `.log.doctor` to `.doctor.log` extension
  - Enables direct opening in macOS Console.app when clicked in Finder
  - More intuitive naming: `brew_update_YYYYMMDD_HHMMSS.doctor.log`
  - All existing doctor files automatically migrated to new format

- 📂 **Repository Structure**
  - Added `.gitignore` rules for user-specific LaunchAgent plist files
  - Excluded personal configuration from version control
  - Cleaner repository with template files only

### Fixed
- 🐛 **LaunchAgent Compatibility**
  - Fixed `ENABLE_NOTIFICATIONS` environment variable handling
  - Resolved `set -e` conflicts with `brew doctor` warnings
  - Fixed `parse_doctor_output` function causing premature exits
  - Added `2>/dev/null` to grep commands for proper error handling
  - Ensured `run_doctor()` always returns success (warnings are informational)

- 🔧 **Notification System**
  - Fixed terminal-notifier path resolution in LaunchAgent environment
  - Added full path (`/opt/homebrew/bin/terminal-notifier`) for reliability
  - Improved notification fallback logic
  - Enhanced verbose logging for notification debugging

### Documentation
- 📖 **README Updates**
  - Added comprehensive notification system documentation
  - Detailed LaunchAgent setup instructions with troubleshooting
  - System Settings permission requirements for terminal-notifier
  - Updated file structure documentation with new naming
  - Added manual LaunchAgent execution instructions

- 🔧 **Configuration Examples**
  - Documented all notification configuration methods
  - Added LaunchAgent environment variable examples
  - Included scheduling examples (weekly, bi-weekly, custom)
  - Troubleshooting section for common notification issues

### Security
- 🔒 **Environment Variable Handling**
  - Improved validation of notification settings
  - Secure handling of PATH in LaunchAgent context
  - Proper escaping in notification messages

## [2.0.0] - 2024-12-06

### 🎉 Major Release - Complete Rewrite

This version represents a complete rewrite of the Homebrew Update Assistant with enterprise-grade security, reliability, and user experience improvements.

### Added
- 🔐 **Enhanced Security Framework**
  - Input validation for all user inputs and environment variables
  - Eliminated unsafe `eval` usage with secure command execution
  - Path sanitization and validation
  - Secure configuration file loading with validation

- 🎯 **Advanced Error Handling**
  - Specific exit codes for different error types (network, disk space, Homebrew errors)
  - Intelligent retry logic with exponential backoff
  - Graceful degradation for non-critical failures
  - Better error recovery and user guidance

- ⚙️ **Configuration System**
  - File-based configuration support (`~/.brew_update_config`)
  - Environment variable validation and override support
  - Package exclusion lists for formulae and casks
  - Configurable backup retention and cleanup settings

- 🖱️ **Interactive Features**
  - Clickable file links for logs and backups (terminal-aware)
  - Terminal capability detection (iTerm2, VS Code, Terminal.app)
  - Smart output formatting based on terminal capabilities
  - Non-blocking automation mode for CI/CD integration

- 📋 **Intelligent Doctor Output**
  - Smart parsing of Homebrew doctor warnings vs errors
  - Contextual help for common issues (formula conflicts, linking problems)
  - User-friendly explanations for technical warnings
  - Detection of informational-only messages

- 🔧 **Enhanced CLI Interface**
  - Improved argument parsing with validation
  - Better help text with practical examples
  - Comprehensive error messages with suggestions
  - Support for `--` argument separator

### Improved
- 🚀 **Performance Optimizations**
  - Eliminated duplicate command executions (autoremove check)
  - Better timeout handling with fallback mechanisms
  - Optimized backup cleanup with safer file operations
  - Parallel-ready architecture for future enhancements

- 🎨 **User Experience**
  - Better progress indicators and status reporting
  - Color-coded output with consistent formatting
  - Improved verbose mode with structured logging
  - Enhanced final summary with actionable file links

- 🛡️ **Reliability Improvements**
  - Better network connectivity handling
  - Enhanced disk space monitoring with specific thresholds
  - Improved backup creation and rotation logic
  - More robust command execution with proper error propagation

### Security
- 🔒 **Critical Security Fixes**
  - Removed all `eval` usage that could lead to command injection
  - Added comprehensive input validation patterns
  - Implemented safe command array execution
  - Enhanced file path validation and sanitization

### Fixed
- 🐛 **Bug Fixes**
  - Fixed inconsistent return code logic in package checking
  - Resolved timeout handling on systems without `gtimeout`
  - Fixed backup cleanup edge cases with special characters
  - Corrected terminal detection for better cross-platform support

### Changed
- 💔 **Breaking Changes**
  - Configuration file format updated (backward compatible values)
  - Some internal function signatures changed (external API unchanged)
  - Error codes standardized (may affect scripts checking specific codes)

### Deprecated
- ⚠️ **Deprecations**
  - Old environment variable names (still supported with warnings)
  - Legacy configuration options (redirected to new equivalents)

## [1.0.0] - 2024-01-01

### Added
- Initial release of Homebrew Update Assistant
- Basic Homebrew update automation
- Simple backup creation
- Command-line argument support
- Basic error handling and logging
- macOS `.command` extension support
- Color-coded terminal output
- Dry-run mode for preview functionality

### Features
- Automatic Homebrew updates
- Package upgrade management
- Basic cleanup operations
- Simple logging system
- Interactive confirmation prompts

---

## Migration Guide

### Upgrading from v1.x to v2.x

#### Configuration Changes
If you were using environment variables in v1.x:
```bash
# Old (still works with deprecation warning)
export TIMEOUT=600

# New (recommended)
export BREW_UPDATE_TIMEOUT=600
```

#### Script Behavior
- The script now validates all inputs by default
- Error handling is more strict (may catch issues that were previously ignored)
- Backup retention is now configurable (defaults to 5 backups instead of fixed)

#### New Configuration File
Create `~/.brew_update_config` to customize behavior:
```bash
# Example configuration
MAX_BACKUP_COUNT=10
EXCLUDED_FORMULAE="php@7.4 node@14"
LOG_LEVEL=INFO
```

---

## Upcoming Features

### Planned for v2.2.0
- [ ] LaunchAgent installer/uninstaller scripts for easy setup
- [ ] Configuration validation and generation commands
- [ ] Version and system info commands
- [ ] Git integration for automatic Brewfile commits
- [ ] Enhanced progress bars and status indicators
- [ ] Update history tracking and analytics
- [ ] Monthly summary reports

### Planned for v2.3.0
- [ ] Web dashboard for update monitoring
- [ ] Advanced package filtering and policies
- [ ] Integration with CI/CD platforms
- [ ] Custom hook system for pre/post operations
- [ ] Automated testing suite
- [ ] GitHub Actions CI/CD

### Completed Features
- ✅ Notification system integration (v2.1.0) - macOS native notifications
- ✅ Package update scheduling and policies (v2.1.0) - LaunchAgent support
- ✅ Automatic log archiving (v2.1.0) - 30-day retention

---

**Full Changelog**: https://github.com/jxman/brew-updates/compare/v1.0.0...v2.1.0
