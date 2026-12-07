# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is **Brew Updates** (GitHub `jxman/brew-updates`, formerly homebrew-update-assistant): a production-ready bash script that automates Homebrew package management on macOS and Linux. The script provides enterprise-grade security, intelligent error handling, and an enhanced user experience.

### Core Architecture

- **Single File Design**: `brew-updates.sh` - Complete standalone bash script (~1,600 lines)
- **Bash 3.2 Compatible**: The LaunchAgent runs it with macOS `/bin/bash` 3.2, so no associative arrays or `mapfile`, and guard empty array expansions under `set -u`
- **UI Contract**: Each run writes `~/.brew_logs/brew_update_<RUN_ID>.summary.json` for the SwiftUI app. See [docs/run-summary-schema.md](docs/run-summary-schema.md); bump `SUMMARY_SCHEMA_VERSION` on breaking changes
- **Run Lock**: `~/.brew_logs/.brew-updates.lock/` prevents overlapping runs (exit code 5)
- **Configuration System**: Optional `~/.brew_update_config` for user customization
- **Logging & Backups**: Automatic file management in `~/.brew_logs/` and `~/.brew_backups/`
- **Terminal Integration**: Smart detection and clickable links for supported terminals

### Key Features

- **Security-First**: Input validation, no eval usage, safe command execution
- **Intelligent Retry**: Exponential backoff for network operations
- **Configuration Support**: File-based and environment variable configuration
- **Terminal Awareness**: Clickable links in iTerm2, VS Code terminal, etc.
- **Package Exclusion**: Support for excluding specific formulae/casks from updates

## Development Commands

### Deployment Process

**CRITICAL**: The script lives in three places:
- **Source/Development**: `~/Documents/my-projects/scripts/brewUpdates/` (edit here)
- **App-installed copy**: `~/Library/Application Support/Brew Updates/brew-updates.sh`. The LaunchAgent (`com.jxman.brew-updates`) and the app run this one. The app bundles the script (`app/project.yml` copies it into Resources) and `ScriptInstaller` installs it at every launch when the copy is missing or different
- **Command-line copy**: `~/bin/brew-updates.sh`, deployed by `scripts/setup.sh` for running by hand and for script-only users (no app)

**After changing `brew-updates.sh`, deploy it to scheduled runs by reinstalling the app:**

```bash
cd ~/Documents/my-projects/scripts/brewUpdates
./scripts/install-app.sh   # quit the app first; it installs the new script when it next opens
./scripts/setup.sh         # optional: also update ~/bin for running by hand
```

`scripts/setup.sh` copies the script to `~/bin/`, keeps an existing LaunchAgent plist so a custom schedule survives (`--reset-launchagent` regenerates the default), moves a `com.user.brew-update` LaunchAgent to the new label, reloads it and verifies checksums. Once the app has adopted the LaunchAgent, setup.sh warns that scheduled runs use the app's copy.

**NEVER edit an installed copy directly** - always edit the source and deploy.

See [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) for full deployment workflow.

### Testing
```bash
# Test without making changes (recommended for development)
./brew-updates.sh --dry-run --verbose

# Test specific functionality
./brew-updates.sh --help
./brew-updates.sh --skip-casks --dry-run
./brew-updates.sh --yes --verbose  # Automation mode

# Test error handling (simulate network issues, etc.)
export BREW_UPDATE_TIMEOUT=5  # Short timeout for testing
./brew-updates.sh --dry-run

# Test the copy scheduled runs use
"$HOME/Library/Application Support/Brew Updates/brew-updates.sh" --dry-run --verbose

# Verify source and installed copies match
md5 brew-updates.sh "$HOME/Library/Application Support/Brew Updates/brew-updates.sh" ~/bin/brew-updates.sh
```

### Code Validation
```bash
# Check bash syntax
bash -n brew-updates.sh

# Use shellcheck if available (brew install shellcheck)
shellcheck brew-updates.sh

# After validation, deploy changes
./scripts/install-app.sh
```

## SwiftUI App (`app/`)

- Native macOS app (menu bar + window), Swift 6, macOS 15+. Phases 1–4 done (viewing; run/check for updates/upgrade selected with live output, pin and exclude; Settings window; menu bar/Dock status, backup compare/restore, notification links)
- The Xcode project is **generated** by XcodeGen from `app/project.yml` and is gitignored. Run `cd app && xcodegen generate` after adding/removing files; never change settings in Xcode's project editor
- Layout (`app/BrewUpdates/`): `App/` (`@main`, `AppDelegate`) · `Models/` (pure parsing, no UI) → `Services/` (files, `brew`, `launchctl`, notifications) → `State/` (`AppModel` + `AppModel+*.swift`, `@Observable`, `@MainActor`) → `Views/<Screen>/` (one folder per sidebar screen, shared pieces in `Views/Shared/`) · `Resources/` (asset catalog, bundled scripts). Only `Models/` and `Services/` are compiled into the tests, so keep UI out of them
- The app must only ever invoke its **installed** script (`AppPaths.deployedScript`, `~/Library/Application Support/Brew Updates/`), read run data via `*.summary.json` (docs/run-summary-schema.md), and check `SystemStatus.minimumScriptVersion`
- Standalone setup (`AppModel+Installation.swift`, run at every launch before the first refresh): `ScriptInstaller` copies the bundled script over the installed one when they differ (atomic rename, so a run in progress keeps reading its old file), then, holding the run lock, `LaunchAgentService.adoptExistingAgent` moves a `com.user.brew-update` plist to `com.jxman.brew-updates` (old plist kept as `.migrated`, on/off state kept) or points a plist with the new label at the installed script. `LaunchAgentPlist.adopting` only changes `Label`, the script path and `AssociatedBundleIdentifiers`. Failures show in the orange banner (`installationError`). The script recognises both labels as `scheduled`
- First-run setup (`Views/Setup/SetupView.swift`, `AppModel+Installation.swift`): a sheet on the main window when no LaunchAgent exists (`needsSetup`), unless "Not Now" set the `setupPostponed` default. `LaunchAgentService.install` writes `LaunchAgentPlist.make` and bootstraps it; the notification choice goes to `~/.brew_update_config` (the config file overrides the plist environment). `-ShowSetup YES` opens it in preview mode, which writes to `Application Support/Brew Updates/SetupPreview/` with a no-op launchctl. Use that to try it on this Mac; never remove the real LaunchAgent to test setup
- Launcher (`app/Launcher/main.swift`, target `BrewUpdatesLauncher`, embedded in `Contents/MacOS`): the LaunchAgent runs `brew-updates-launcher <script> <flags>`, which only `execv`s `/bin/bash` with its arguments. macOS honours `AssociatedBundleIdentifiers` only when the job's program is signed by the app's team, so with `/bin/bash` the job showed in Login Items as "bash" from an unidentified developer. `ScriptInstaller.installLauncher` copies it next to the script; `LaunchAgentPlist.isAdopted` requires it, so older `/bin/bash` plists are repointed at launch. `install-app.sh` signs it before the app (signing the app doesn't re-sign nested executables). Check attribution with `sudo sfltool dumpbtm` (`Parent Identifier: 2.com.jxman.BrewUpdates`, not `Unknown Developer`)
- Schedule time zone (`Models/ScheduleTimeZone.swift`, `State/AppModel+ScheduleZone.swift`): launchd only fires in the Mac's zone and keeps the zone it saw at login (reloading the job doesn't refresh it), so the plist wakes the script every half hour (`ScheduleDraft.launchdIntervals`, minute and minute+30) with `--scheduled-gate daily@08:00` and the script decides in `SCHEDULE_TIMEZONE` whether the time has come, once per day (marker `~/.brew_logs/.last-scheduled-run`; quiet exit before the lock, logs or summary). `Schedule.parse` turns the gate back into the user's intervals (`isGated`); `LaunchAgentService.upgradeToGatedSchedule` converts older plists at launch and `pinScheduleTimeZoneIfUnset` writes the Mac's zone. When the Mac's zone differs (by offset) from a fixed one, `TimeZoneChange.detect` drives a banner + notification: "run at that time here" rewrites `SCHEDULE_TIMEZONE`, "keep" stores `timeZoneAnsweredFor` in UserDefaults; `askOnTimeZoneChange` turns it off. Changing the zone never reloads launchd. `BREW_UPDATE_GATE_NOW="YYYYMMDD HHMM W DD"` replaces the clock when testing the gate by hand
- A due gated run first passes `scheduled_run_ready` (HTTPS to github.com and formulae.brew.sh; on battery, `pmset -g systemstate` must list Graphics), otherwise it exits without marking the day and notes why in `~/.brew_logs/schedule-wait.log`. A `brew update` failure with the network gone exits 2 and clears the marker, up to 3 times a day (`.schedule-attempts`) and sets `will_retry` in the summary, so no notification. `.schedule-waiting` (`<epoch> network|background-wake`, written by `mark_schedule_waiting`, removed when a scheduled run ends without a retry) feeds `ScheduleWait` and the Dashboard's Schedule card (`State/AppModel+ScheduleStatus.swift`). `UpdateOverdue` counts scheduled runs missed since the last real update (3 for daily schedules, 2 otherwise, ignoring the last hour) and `notifyIfOverdue` shows one notification per gap (UserDefaults `overdueNotifiedFor`; `notifyWhenOverdue`, on by default, in Settings > Schedule). Clicking a notification whose identifier isn't a run ID opens the Dashboard. `AppModel.nextScheduledRun(after:)` (`Schedule.nextRun(after:in:lastRunDay:)`) reads the marker (`scheduleMarkerDay`) so "Next run" skips today once it has run; `saveSchedule` deletes the marker when `reopensToday` says the new time is still ahead today
- Uninstall (Settings > Uninstall, `Views/Settings/UninstallSettingsView.swift`): `AppUninstaller` does what `scripts/uninstall.sh` does, holding the run lock: `bootout` of both labels, then moves the plists (+ `.app-backup`, `.migrated`), the Application Support folder and the app marker to the Trash, and optionally logs, backups and config. It leaves `~/bin/brew-updates.sh` (setup.sh's copy) alone. Tests pass `FakeLaunchctl` and a deleting `discard` so they never fill the real Trash
- All `brew` calls set `HOMEBREW_NO_AUTO_UPDATE=1`, so the only state changes are explicit user actions (pin/unpin). Updates and upgrades always go through the script (`ScriptRunner`, with `--yes --no-color` and `BREW_UPDATE_TRIGGER=app`)
- Stopping a run sends SIGINT to the script and its children (like Ctrl-C), so it still writes a `cancelled` summary and releases the lock
- Exclusions are written to `~/.brew_update_config` by `ConfigEditor`, which only rewrites the `EXCLUDED_*` line and keeps comments. Names must match the script's regex or it drops the whole list
- Schedule edits go through `LaunchAgentService`: rewrite the plist (backup `<plist>.app-backup`), then `launchctl bootout` + `bootstrap`. Never reload while the run lock is held, because bootout stops a scheduled run in progress. On/off uses `launchctl enable`/`disable` so it survives logins. Tests must never call the real launchctl: pass `FakeLaunchctl` (`BrewUpdatesTests/Support/`) to `LaunchAgentService`
- Every brew/script call from the app uses `BrewService.searchPath`, the same PATH the LaunchAgent sets. `brew bundle dump` silently drops VS Code extensions when `code` (in /usr/local/bin) isn't on PATH
- Restores (`brew bundle install --no-upgrade` of the missing taps/formulae/casks) and uninstalls hold the script's run lock via `RunLock` (`Services/RunLock.swift`), which follows the script's `acquire_lock` protocol (`AppModel+Packages.swift`, `runLiveHoldingLock`)
- Casks: `CaskAppLocator` finds each cask's app (current `app`/`uninstall delete` artifacts plus the Caskroom `INSTALL_RECEIPT.json`, which keeps pre-rename names) in /Applications and ~/Applications. `auto_updates` casks show the app's own version and update date (Info.plist modification time); brew's record goes stale because `brew outdated` and the script skip them. Never count them as outdated
- Security: scans are snapshots, so the view hides findings for formulae no longer installed (`Vulnerability.partition`). **Scan Now** (`SecurityScanner`) runs the script's grype command as JSON, keeps the result in memory only, and is disabled while a run is in progress. It isn't added to the trend chart, whose counts come from the script's table report. **Install grype** (`GrypeInstallRow`, setup sheet and Security screen) runs `brew install grype` holding the run lock (`SecurityScanModel.installGrype`)
- Layout: the window enforces only the content's minimum size (`.windowResizability(.contentMinSize)`). Give side-by-side panes an explicit `idealWidth`, and never use `.fixedSize(horizontal: false, vertical: true)` on long text without a `minWidth` or `.lineLimit`: its minimum height at zero width is huge and pushes the sidebar out of the window (app/GUIDE.md concept 34). Check layout changes in the VM at the 960 × 652 minimum
- Password prompts: uninstalls and restores set `SUDO_ASKPASS` to the bundled `Resources/brew-askpass.sh` (an osascript password dialog; brew keeps that variable and runs `sudo -A`). The script prints the password only to sudo; never log it, write it anywhere, or use askpass for script runs
- Unreadable casks: `brew info --installed` silently drops casks it can't load (no stderr). `BrewService.unreadableCasks` compares Caskroom folders with the loaded casks, reads the receipt's tap/version, and runs `brew info --cask` only for those to get the error
- Doctor shows the app's own checks (`AppModel.appDoctorIssues`, e.g. `DoctorIssue.missingCaskApps`, `.unreadableCasks`) next to the newest brew doctor report only; they aren't part of the logged history
- Dependencies: `PackageDependencies` works them out from `brew info`'s `runtime_dependencies` (recursive, with `declared_directly`), so no extra brew calls. "Leftover" must match `brew autoremove`: nothing installed lists the formula at all, directly or indirectly (old receipts can still list e.g. `icu4c@78`)
- Uninstall (Installed view, Doctor's Clear Record) goes through `UninstallPlan`: full names, `--formula`/`--cask` when the selection is one kind, and when other installed formulae need a selected one (from `runtime_dependencies`; brew then removes none of the formulae) the dialog offers only `includingDependents`, the selection plus everything that needs it. Never pass `--ignore-dependencies` or `--zap`
- `brewupdates://run/<RUN_ID>` and `brewupdates://<section>` links are parsed by `AppLink`
- Notifications: one per run, sent from the script's EXIT trap after the summary. When `~/.brew_logs/.brew-updates-app` points at an existing app, the app shows it (`NotificationService`, `UNUserNotificationCenter`, built by `RunNotification` from the summary's `notifications_enabled`); the script only starts the app if it isn't running (`open -g --env BREW_UPDATES_BACKGROUND_LAUNCH=1`, which suppresses the window). Otherwise the script falls back to `osascript`. terminal-notifier is no longer used
- Tests (Swift Testing) compile `Models/` and `Services/` directly into an unhosted test bundle. Hosted tests hang because a menu bar app never quits. Test files mirror the source: `BrewUpdatesTests/Models/<File>Tests.swift` and `Services/<File>Tests.swift` for `<File>.swift`; shared fixtures and helpers go in `Support/`
- Build/test from the terminal with the default DerivedData (`~/Library/Developer`). A `-derivedDataPath` inside `~/Documents` makes `xctest` block on a Documents permission prompt:
  ```bash
  cd app && xcodebuild -project BrewUpdates.xcodeproj -scheme BrewUpdates -destination 'platform=macOS,arch=arm64' test
  ```
- Lint: `swiftlint lint --strict` (config `app/.swiftlint.yml`), enforced by the pre-commit hook `hooks/swiftlint.sh`
- Doctor screen: `DoctorReport` parses `*.doctor.log` text (`brew doctor --json` exists but is hidden from `--help`, so not relied on). `DoctorCheck` recognises warnings by headline fragments taken from Homebrew's `Library/Homebrew/diagnostic.rb`; add advice there plus a test when a new warning shows up. **Check Now** runs `brew doctor --verbose` (read-only) and keeps the result in memory only, never in `~/.brew_logs`. Fixes are copy-to-clipboard; the app does not run them
- Releases: `scripts/release.sh` builds the notarized DMG (Apple silicon only, Developer ID, hardened runtime) into `dist/`; setup and steps in docs/DEPLOYMENT.md "Releasing the app". Release builds and install-app.sh both sign with `--options runtime`, so test anything that starts processes or loads code with the installed copy, not only Debug
- App updates: Sparkle 2 (Swift package, exact version in `app/project.yml`), wrapped by `State/AppUpdater.swift` (State, since tests don't link Sparkle). Off in Debug builds and before the app is in Applications. Feed `SUFeedURL` = `releases/latest/download/appcast.xml`, so a release must upload the DMG and `dist/appcast.xml` (written and EdDSA-signed by release.sh with the `brew-updates` keychain key) together. Sparkle compares `CFBundleVersion` (git commit count), so builds must keep increasing. Signing nested code (Sparkle's Autoupdate/Updater.app, the launcher) is shared in `scripts/lib/sign-app.sh`; the XPC services are removed because the app isn't sandboxed. The app menu item is "Check for App Updates…" because the toolbar's Check for Updates means Homebrew
- Homebrew cask: `jxman/homebrew-tap` (local clone `~/Documents/my-projects/homebrew-tap`), `Casks/brew-updates.rb` with `auto_updates true`. After each `gh release create`, run `scripts/update-cask.sh` (downloads the published DMG for the sha256, `brew style`, commit, push). Homebrew 7 refuses `brew audit`/`livecheck` on untrusted taps (`brew trust jxman/tap` first), but installing by full name and loading the installed cask work untrusted
- App location: opened from the DMG, a translocated copy or Downloads (`AppLocation`, Models), the window shows only `MoveToApplicationsView` and `AppModel.start()` does nothing (no app marker, no script install, no setup), and the menu bar icon is hidden. `AppMover` copies to /Applications via a staging name. Quitting another running copy needs `forceTerminate()`: `terminate()` is an Apple event, which the hardened runtime blocks
- Installed copy: `scripts/install-app.sh` builds Release into `/Applications/Brew Updates.app` (+ Desktop alias), signed with the Apple Development certificate (ad hoc if there is none). It refuses to run while that copy is open. Re-run it after app changes the user wants in their everyday copy. `--package` makes a signed zip in `dist/` (gitignored) instead
- Reopen: `.defaultLaunchBehavior(.suppressed)` (background launch) also stops SwiftUI opening the window on a later icon click, so `AppDelegate.applicationShouldHandleReopen` opens it with the `OpenWindowAction` that `MenuBarLabel` hands over. Keep it. After `install-app.sh`, run `scripts/smoke-reopen.sh` whenever launch, window or menu bar code changes, and before tagging a release (it needs the app quit first)
- App versions: `MARKETING_VERSION` in `app/project.yml`, bumped per release with a CHANGELOG `[App X.Y.Z]` entry and a git tag `app-vX.Y.Z` (separate from the script's version). `CURRENT_PROJECT_VERSION` stays 0 (= development build); install-app.sh passes the git commit count. Personal use only for now, so no Developer ID or notarization
- App icon: edit `app/Icon/AppIcon.svg`, then run `app/Icon/make-icon.sh` (sips renders every size into `Resources/Assets.xcassets/AppIcon.appiconset`). Don't edit the PNGs directly
- The user is learning SwiftUI and Xcode: explain new SwiftUI concepts briefly in code comments and keep `app/GUIDE.md` current

## Code Structure

### Main Functions Flow
1. `main()` - Entry point, orchestrates entire process
2. `parse_arguments()` - CLI argument handling with validation
3. `load_config()` - Configuration file processing
4. `update_homebrew()` - Core Homebrew update logic
5. `check_outdated_packages()` - Package discovery and filtering
6. `upgrade_packages()` - Package upgrade execution
7. `run_doctor()` - Health check with intelligent output parsing
8. `cleanup_homebrew()` - Cleanup and maintenance

### Security Architecture
- **Input Validation**: `validate_input()` with regex patterns
- **Safe Execution**: `run_with_timeout()` and `run_with_retry()` functions
- **Path Sanitization**: All file paths validated before use
- **No Eval Usage**: Commands executed as arrays, not strings

### Error Handling
- **Exit Codes**: Specific codes for different error types
  - `0`: Success
  - `1`: General error
  - `2`: Network error
  - `3`: Disk space error
  - `4`: Homebrew error
  - `5`: Another run is already in progress
- **Capturing exit codes**: Use `cmd || rc=$?`, never `if ! cmd; then rc=$?` (inside that branch `$?` is always 0)
- **Retry Logic**: Exponential backoff with configurable max retries
- **Graceful Degradation**: Continue operation when non-critical components fail

## Configuration System

### Environment Variables
- `BREW_UPDATE_TIMEOUT`: Command timeout (default: 300s)
- `BREW_UPDATE_MAX_RETRIES`: Retry attempts (default: 3)
- `BREW_UPDATE_TRIGGER`: Label for the run summary's `trigger` field (e.g. `app`)
- `NO_COLOR`: Disable colored output (same as `--no-color`)

### Config File Format
The `~/.brew_update_config` file uses key=value format with validation:
- `MAX_BACKUP_COUNT`: Number of Brewfile backups to keep
- `LOG_RETENTION_DAYS`: Delete per-run files older than this
- `EXCLUDED_FORMULAE`: Space-separated package names to skip (exact match)
- `EXCLUDED_CASKS`: Space-separated cask names to skip (exact match)
- `SKIP_CASKS_BY_DEFAULT` / `CLEANUP_BY_DEFAULT`: Run defaults
- `SECURITY_SCAN_ENABLED`, `SECURITY_SCAN_SEVERITY`, `ENABLE_NOTIFICATIONS`
- `SCHEDULE_TIMEZONE`: IANA zone the schedule's time of day is in (`local` or unset = the Mac's zone); read by the schedule gate and the app
- Values may be quoted and may carry a trailing ` # comment`
- Retired (ignored): `AUTO_UPGRADE`, `LOG_LEVEL`, `BACKUP_RETENTION_DAYS`

## Important Implementation Notes

### Security Considerations
- Never use `eval` or similar dangerous constructs
- All user inputs must be validated with regex patterns
- File paths must be sanitized to prevent directory traversal
- Commands should be executed as arrays, not concatenated strings

### Terminal Integration
- The script detects terminal capabilities for clickable links
- `create_clickable_link()` handles different terminal types (iTerm2, VS Code, Terminal.app)
- Color output is conditional based on terminal support

### Backup System
- Automatic Brewfile backups before operations
- Configurable retention with cleanup of old backups
- Safe file operations to prevent corruption

### Package Filtering
- Supports exclusion lists for both formulae and casks
- Uses regex patterns for filtering outdated packages
- Validates package names before processing

## Common Development Patterns

### Adding New Features
1. Add command-line option in `parse_arguments()`
2. Add validation if needed in `validate_input()`
3. Implement feature following existing patterns
4. Add verbose logging with `log_verbose()`
5. Update help text in `show_usage()`

### Error Handling Pattern
```bash
if ! some_operation; then
    log_error "Failed to perform operation"
    return $EXIT_SPECIFIC_ERROR
fi
```

### Safe Command Execution
```bash
# Good - uses array and proper error handling
if run_with_retry "brew update" "Homebrew update"; then
    log_success "Operation completed"
else
    log_error "Operation failed"
    return $EXIT_HOMEBREW_ERROR
fi
```

## Testing Strategy

### Manual Testing Scenarios
1. **Normal Operation**: Full update cycle with various flags
2. **Network Issues**: Simulate connection problems
3. **Disk Space**: Test low disk space handling
4. **Configuration**: Test various config file scenarios
5. **Terminal Types**: Test in different terminal applications

### Edge Cases to Test
- Empty/invalid configuration files
- Network connectivity issues during operations
- Homebrew command failures
- Disk space exhaustion
- Package exclusion lists with special characters

## Documentation Standards

- All functions should have clear, descriptive names
- Complex logic should include inline comments explaining the "why"
- Error messages should be actionable and user-friendly
- Log messages should be structured and searchable
