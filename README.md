<p align="center">
  <img src="docs/images/logo.png" alt="Brew Updates app icon: a beer mug with a green upgrade arrow" width="128" height="128">
</p>

# Brew Updates

[![Download](https://img.shields.io/github/v/release/jxman/brew-updates?display_name=release&label=download&color=brightgreen)](https://github.com/jxman/brew-updates/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
![Bash](https://img.shields.io/badge/Bash_3.2+-4EAA25?logo=gnubash&logoColor=white)
![Homebrew](https://img.shields.io/badge/Homebrew-FBB040?logo=homebrew&logoColor=black)
![Swift](https://img.shields.io/badge/Swift_6-F05138?logo=swift&logoColor=white)
![macOS](https://img.shields.io/badge/SwiftUI_macOS_15+-000000?logo=apple&logoColor=white)

A Mac app that keeps Homebrew and everything you installed with it updated, backed up, health-checked and scanned for vulnerabilities, on a schedule, and shows you what changed.

## What it does

- **Unattended updates.** A LaunchAgent runs the script daily at 3 AM: `brew update`, upgrade outdated formulae and casks (respecting pins and exclusions), then `brew cleanup`.
- **Safety net.** Before every update or upgrade it takes a Brewfile backup. Runs never overlap, network calls retry with backoff, and each step has its own exit code.
- **Health and security reports.** Every run saves a `brew doctor` report, a [Grype](https://github.com/anchore/grype) vulnerability scan of the Cellar, a `brew vulns` (OSV.dev) scan of installed formulae, and a list of deprecated or disabled packages.
- **Machine-readable results.** Each run writes a `*.summary.json` and ends with one macOS notification; with the app installed, the app shows it and clicking it opens the run.
- **Housekeeping visibility.** The app shows what you can clean up: packages nothing needs any more, deprecated or disabled packages, and packages with security issues you might want to upgrade, replace or remove.
- **Menu bar and window app.** The app shows runs, installed packages, Security and Doctor findings, and backups. From it you can update, check for updates, upgrade, pin, exclude, uninstall, restore and edit the schedule.
- **Simple to install and keep current.** A notarized download sets everything up on first launch, and the app updates itself.

**Install:** [download the app](https://github.com/jxman/brew-updates/releases/latest) or run `brew install --cask jxman/tap/brew-updates`, then follow [Getting started](#getting-started).

<p align="center">
  <a href="docs/images/app-tour.gif"><img src="docs/images/app-tour.gif" alt="Animated tour of the Brew Updates app: Dashboard, Installed, Runs, Security, Doctor and Backups" width="800"></a>
</p>


## Contents

**Using Brew Updates**

- [Getting started](#getting-started)
- [Privacy and permissions](#privacy-and-permissions)

**[How it works](#how-it-works)**

- [Architecture](#architecture)
- [Tech stack and dependencies](#tech-stack-and-dependencies)
- [The update script](#the-update-script)
- [Security scanning](#security-scanning)
- [Notifications](#notifications)
- [The Brew Updates app](#the-brew-updates-app)
  - [Finding what to clean up or replace](#finding-what-to-clean-up-or-replace)
- [App updates](#app-updates)
- [Data model: files on disk](#data-model-files-on-disk)
- [Configuration](#configuration)
- [Project structure](#project-structure)
- [Development](#development)
- [Deployment](#deployment)
- [Troubleshooting](#troubleshooting)
- [Known constraints](#known-constraints)
- [Roadmap](#roadmap)

## Getting started

**You need** a Mac with Apple silicon (M1 or later) running macOS 15 Sequoia or later, and [Homebrew](https://brew.sh). Not sure what your Mac has? **Apple menu → About This Mac** shows the chip and the macOS version.

### 1. Download and install

Pick one way. Both install the same notarized app, and it keeps itself up to date either way.

**Option A: with Homebrew** (one command)

```bash
brew install --cask jxman/tap/brew-updates
```

Then go to [step 2](#2-open-it).

**Option B: download it**

1. Download **Brew-Updates-X.Y.Z.dmg** from the [latest release](https://github.com/jxman/brew-updates/releases/latest) (under **Assets**) and open it.
2. In the window that opens, drag **Brew Updates** onto the folder next to it:

   <img src="docs/images/install/drag-to-applications.png" alt="The Install Brew Updates window: drag the Brew Updates icon onto the Applications folder" width="362">

3. Eject **Install Brew Updates** in the Finder sidebar. You can delete the downloaded file.

### 2. Open it

Open **Brew Updates** from your Applications folder. macOS asks once whether to open an app downloaded from the internet: click **Open**. Apple has checked the app for malicious software, so that is the only prompt.

Opened it straight from the download window instead? It offers to move itself to Applications: click **Move to Applications**.

### 3. Choose when it runs

<img src="docs/images/install/setup-sheet.png" alt="The Welcome to Brew Updates setup window: Homebrew found, daily updates at 3:00 AM, notifications on, and a button to install grype" width="435">

- Pick **Daily**, **Weekly** or **Monthly** and a time. If your Mac is asleep then, the update runs when it wakes.
- Leave **Notify me** on to get one message when each update finishes. macOS asks you to allow notifications.
- **Install grype** (recommended) adds a deeper security check. It takes one click and installs through Homebrew.
- Click **Set Up**. macOS may say a background item was added: that's the schedule, listed as **Brew Updates** in **System Settings → General → Login Items**.

No Homebrew yet? The window shows the one-line install command from [brew.sh](https://brew.sh) to copy into Terminal.

Prefer the update script on its own, without the app? See [Install from source](#install-from-source).

### Day to day

- **Menu bar:** the mug icon shows how many packages have updates. Click it to update now, check for updates or open the app.
- **After each run:** one notification. Click it to see what was updated.
- **The app keeps itself up to date.** It asks before installing a new version of itself.
- **Help** (⌘?) explains every screen.

### Questions

<details>
<summary><b>Is it safe to install?</b></summary>

The app is signed with an Apple Developer ID and notarized: Apple scanned it for malicious software before it was published. Its updates are signed too, so only updates from this project are installed. All of the source code is in this repository.
</details>

<details>
<summary><b>What does it change on my Mac?</b></summary>

On your schedule it runs Homebrew's own commands (`brew update`, `brew upgrade`, `brew cleanup`) after saving a backup list of everything installed. It never removes a package unless you ask it to, and it leaves pinned and excluded packages alone. Its own files are a small script, logs and backups in your home folder; see [Data model](#data-model-files-on-disk).
</details>

<details>
<summary><b>Does it update my apps too?</b></summary>

Apps you installed with Homebrew (`brew install --cask`) yes, except apps that update themselves. Turn this off with **Settings → Updates → Include casks**. App Store apps and apps you installed yourself aren't touched.
</details>

<details>
<summary><b>Does the app need to stay open?</b></summary>

No. Scheduled updates run even when the app is closed. The app only shows results and lets you act on them.
</details>

<details>
<summary><b>Does it send my data anywhere?</b></summary>

No. There's no account and no analytics. It connects only to Homebrew, the vulnerability databases and GitHub (for its own updates). See [Privacy and permissions](#privacy-and-permissions).
</details>

<details>
<summary><b>How do I change the time or pause it?</b></summary>

**Settings → Schedule** (⌘,). Turn scheduled updates off there, or change the days and time.
</details>

<details>
<summary><b>How do I uninstall it?</b></summary>

**Settings → Uninstall** stops the schedule and moves the app's files to the Trash, and optionally your logs, backups and settings. Then quit the app and drag it to the Trash. Homebrew and your packages stay as they are.
</details>

<details>
<summary><b>Something went wrong</b></summary>

The **Runs** screen shows each run's log, and **Doctor** explains Homebrew's warnings with fixes. See also [Troubleshooting](#troubleshooting), or [open an issue](https://github.com/jxman/brew-updates/issues).
</details>

## Privacy and permissions

The app has no account, no analytics and no server of its own. Everything stays on your Mac in the files listed under [Data model](#data-model-files-on-disk).

| Connection | Why |
| --- | --- |
| Homebrew (GitHub and Homebrew's servers) | `brew update`, upgrades and package info, as when you run `brew` yourself |
| Grype vulnerability database | Downloaded and refreshed by Grype, if installed |
| OSV.dev | `brew vulns` looks up installed formulae |
| GitHub Releases | The daily app update check and update downloads |

| macOS asks for | Why |
| --- | --- |
| Notifications | One notification when each run finishes (optional) |
| Background item (Login Items) | The LaunchAgent that runs daily updates; it shows as **Brew Updates** |
| Your password | Only when Homebrew needs it, e.g. some cask installs or uninstalls. macOS's own password dialog passes it to `sudo`; the app never stores or logs it |

## How it works

The rest of this README is for anyone who wants to review the design: how the script and the app fit together, what runs when, and how it's built, tested and released.

From download to daily runs:

```mermaid
flowchart LR
    dmg["Download DMG<br/>(notarized)"] --> drag["Drag to<br/>Applications"]
    drag --> open["Open<br/>Gatekeeper check"]
    open --> setup["Setup sheet<br/>schedule, notifications,<br/>Grype"]
    setup --> installed["Script in Application Support<br/>+ LaunchAgent"]
    installed --> updates["Daily runs<br/>+ app updates"]
```

## Architecture

The script is the engine and the only thing that upgrades packages. The LaunchAgent and the app are its two triggers, and `~/.brew_logs` is the contract between them: the script writes run files there and the app reads them.

```mermaid
flowchart TB
    subgraph triggers["Triggers"]
        agent["LaunchAgent<br/>com.jxman.brew-updates<br/>(daily 3 AM)"]
        user["Terminal<br/>(run by hand)"]
        app["Brew Updates.app<br/>(menu bar + window)"]
    end

    script["brew-updates.sh<br/>(installed by the app)<br/>update · upgrade · doctor<br/>deprecations · Grype + brew vulns<br/>cleanup"]

    subgraph files["Local state"]
        logs[("~/.brew_logs<br/>logs, reports, *.summary.json,<br/>run lock")]
        backups[("~/.brew_backups<br/>Brewfiles")]
        config[("~/.brew_update_config<br/>+ LaunchAgent plist")]
    end

    subgraph tools["External tools"]
        brew["Homebrew<br/>brew CLI + GitHub"]
        osv["brew vulns<br/>OSV.dev lookups"]
        grype["Grype<br/>vulnerability DB"]
        notify["Notification Center<br/>osascript fallback"]
        releases["GitHub Releases<br/>DMG + appcast"]
    end

    agent --> script
    user --> script
    app -- "--yes --no-color<br/>BREW_UPDATE_TRIGGER=app" --> script
    script --> files
    script --> tools
    app -- "reads runs, edits config<br/>and schedule" --> files
    app -- "brew info / pin / uninstall<br/>(HOMEBREW_NO_AUTO_UPDATE=1)" --> brew
    app -. "end-of-run notifications<br/>(UserNotifications)" .-> notify
    app -. "daily app update check<br/>(Sparkle)" .-> releases
```

| Component | Lives in | Role |
| --- | --- | --- |
| `brew-updates.sh` | source here, bundled in the app and installed to `~/Library/Application Support/Brew Updates/`; `setup.sh` also deploys it to `~/bin/` for command-line use | Does every update, upgrade, backup, doctor run, deprecation check and vulnerability scan (Grype and `brew vulns`). Holds the run lock |
| LaunchAgent | `~/Library/LaunchAgents/com.jxman.brew-updates.plist` | Runs the app-installed script daily (`--yes --verbose`, notifications on) |
| Brew Updates app | `app/`, downloaded as a DMG and installed to `/Applications/Brew Updates.app` | Installs the script and the LaunchAgent on first launch, then reads `~/.brew_logs` and runs the installed script. Makes only direct `brew` changes the user asks for (pin, uninstall, restore). Scan Now and Check Now run the same read-only scans and `brew doctor` on demand |
| `scripts/setup.sh` | repo | Deploys the script, installs or reloads the LaunchAgent, checks dependencies |
| `scripts/install-app.sh` | repo | Builds and signs the app into `/Applications` (development copy) |
| `scripts/release.sh` | repo | Builds the notarized DMG and the signed update feed for a GitHub release |

Each part is covered in its own section below.

## Tech stack and dependencies

| Layer | Technology |
| --- | --- |
| Script | Bash (compatible with macOS `/bin/bash` 3.2) |
| Scheduling | launchd LaunchAgent |
| Security scan | Grype (Cellar files) + `brew vulns` (OSV.dev), jq for the JSON reports |
| Notifications | The app (`UserNotifications`, clickable), or `osascript` without the app |
| App | Swift 6, SwiftUI, macOS 15+, Swift Charts |
| App project | XcodeGen (`app/project.yml`) |
| App updates | [Sparkle](https://sparkle-project.org) 2.10.1, EdDSA-signed appcast on GitHub Releases |
| Distribution | Developer ID, hardened runtime, notarized DMG (Apple silicon) |
| Quality | ShellCheck, SwiftLint, pre-commit, ggshield, GitHub Actions |

**Runtime dependencies** (setup.sh reports which are missing):

| Dependency | Install | Required? | Without it |
| --- | --- | --- | --- |
| Homebrew | [brew.sh](https://brew.sh) | Yes | Script exits with code 4 |
| git | Xcode Command Line Tools | Yes | Pre-flight check fails |
| Grype | `brew install grype` | For the Grype scan | Grype scan is skipped with a warning |
| `brew vulns` | Built into Homebrew (recent versions) | For the `brew vulns` scan | `brew vulns` scan is reported as `unavailable`; Grype still runs |
| jq | Included with macOS 15+ (`/usr/bin/jq`), or `brew install jq` | For `brew vulns`, the deprecation check and the detailed Grype report | `brew vulns` and the deprecation check are reported as `unavailable`, and Grype writes only its table and JSON reports |
| coreutils | `brew install coreutils` | No | Commands run without `gtimeout` (no timeout) |

**Development dependencies:** Xcode, `brew install xcodegen swiftlint shellcheck ggshield`, and `pre-commit` (via pip).

## The update script

### Run pipeline

```mermaid
flowchart TD
    start(["Start"]) --> ready{"Scheduled start:<br/>due, online and,<br/>on battery, fully awake?"}
    ready -- "no" --> later(["Exit 0, try again<br/>in half an hour"])
    ready -- "yes, or not scheduled" --> lock{"Acquire run lock"}
    lock -- "held by another run" --> exit5(["Exit 5"])
    lock --> cfg["Load config + env vars<br/>validate input"]
    cfg --> pre{"Pre-flight<br/>brew, git, ≥1 GB disk, network"}
    pre -- "fail" --> exitp(["Exit 2 / 3 / 4"])
    pre --> backup["Brewfile backup (not on dry runs)<br/>rotate to MAX_BACKUP_COUNT"]
    backup --> update["brew update<br/>(retry with backoff)"]
    update --> outdated["Find outdated packages<br/>drop pinned, excluded, auto_updates casks"]
    outdated --> before["brew vulns on outdated formulae<br/>(advisory, never blocks)"]
    before --> upgrade["Upgrade formulae, then casks<br/>(confirm unless --yes)"]
    upgrade --> doctor["brew doctor → *.doctor.log<br/>deprecated/disabled check"]
    doctor --> scan["Grype scan → *.security.*"]
    scan --> vulns["brew vulns → *.vulns.json"]
    vulns --> cleanup["brew cleanup + autoremove (not on checks)<br/>prune files older than LOG_RETENTION_DAYS"]
    cleanup --> done["Notification + summary"]
    done --> trap(["EXIT trap: write *.summary.json,<br/>release lock"])
```

The EXIT trap also runs on errors and on Ctrl-C/SIGINT, so every run that got the lock leaves a summary (status `cancelled` if it was interrupted) and releases the lock.

### Usage

```bash
./brew-updates.sh                          # interactive
./brew-updates.sh --dry-run --verbose      # preview, no changes
./brew-updates.sh --check                  # brew update, then preview (what the app's Check for Updates runs)
./brew-updates.sh --yes                    # unattended
./brew-updates.sh --packages "node git" --yes   # upgrade only these
./brew-updates.sh --skip-casks --skip-cleanup   # quick formulae-only run
```

| Option | Description |
| --- | --- |
| `-d, --dry-run` | Show what would be updated without making changes (uses the package index from the last `brew update`) |
| `--check` | Like `--dry-run`, but runs `brew update` first so the pending upgrades are current. Only Homebrew and its index change, no installed packages |
| `-v, --verbose` | Detailed logging |
| `-y, --yes` | Answer yes to all prompts (automation mode) |
| `-s, --skip-casks` | Formulae only |
| `-c, --skip-cleanup` | Skip `brew cleanup` |
| `--skip-security-scan` | Skip the Grype and `brew vulns` scans for this run |
| `-p, --packages LIST` | Only upgrade these packages (space- or comma-separated). Pins and exclusions still apply |
| `--no-color` | Disable colour (also honours `NO_COLOR`) |
| `--version` | Print the script version |
| `-h, --help` | Help with examples |

### Exit codes

| Code | Meaning |
| --- | --- |
| `0` | Success |
| `1` | General error, or some package upgrades failed |
| `2` | Network error |
| `3` | Insufficient disk space |
| `4` | Homebrew error (e.g. `brew update` failed after retries) |
| `5` | Another run is already in progress |

### Safety design

- **No `eval`.** Commands run as arrays, and every config value, env var and package name is checked against a regex.
- **Run lock.** `~/.brew_logs/.brew-updates.lock/` is created with an atomic `mkdir` and records the holder's PID. A stale lock is cleared automatically.
- **Retries.** Network operations use exponential backoff (`BREW_UPDATE_MAX_RETRIES`, `BREW_UPDATE_TIMEOUT`).
- **Scheduled runs wait until they can work.** A due run doesn't start while `github.com` or `formulae.brew.sh` is unreachable over HTTPS, or during a background wake on battery. The day stays open, so a later half-hourly start picks it up; the reason is noted in `~/.brew_logs/schedule-wait.log`, and the app's Dashboard says what it is waiting for and since when. If a run starts and `brew update` then fails with the network gone, it is retried, up to 3 times a day, and only the last attempt can notify. If three daily runs (two weekly or monthly ones) pass with no update, the app sends one "updates have stopped" notification (Settings > Schedule turns it off). Runs you start yourself never wait.
- **Graceful degradation.** A failed doctor run, scan or notification is logged but doesn't stop the run.
- **User privileges only.** The script never calls `sudo` itself.

## Security scanning

After the doctor check, the script runs two scanners with different blind spots:

| | Grype | `brew vulns` |
| --- | --- | --- |
| Looks at | Files in the Cellar | Each formula's source repo and version, looked up in OSV.dev |
| Finds | Dependencies bundled inside formulae (Ruby gems in `cocoapods`, Go stdlib in `terraform`, Python packages in `awscli`) | Vulnerabilities in the formula's own upstream project |
| Doesn't cover | Software without a package manifest | Casks, formulae without a supported source URL (e.g. `hashicorp/tap/terraform`) |
| Unfixed findings | Hidden (`--only-fixed`, so the count tracks what an upgrade can fix) | Shown |
| Needs | `brew install grype` | A Homebrew with `brew vulns`, and `jq` (included with macOS) |

Grype runs `grype dir:$(brew --prefix)/Cellar --only-fixed`. `brew vulns --json` writes `*.vulns.json`, including which formulae it checked and skipped.

```mermaid
flowchart LR
    cellar["Homebrew Cellar"] --> grype["grype --only-fixed"]
    grype --> table["*.security.log<br/>table, filtered by<br/>SECURITY_SCAN_SEVERITY"]
    grype --> json["*.security.json<br/>raw matches"]
    json -- "jq" --> detailed["*.security.detailed.log<br/>file path → owning formula"]
    table --> summary["summary.json<br/>vulnerability count"]
    json --> appsec["App: Security tab<br/>trend chart, fix-available age"]
    formulae["Installed formulae"] --> bv["brew vulns --json"]
    bv --> vjson["*.vulns.json"]
    vjson --> summary
    vjson --> appsec
```

- Grype runs when `SECURITY_SCAN_ENABLED=true` (the default) and grype is installed. `brew vulns` runs when `VULNS_SCAN_ENABLED=true` (the default).
- `SECURITY_SCAN_SEVERITY` sets the lowest level shown in the console and log for both scans (`LOW`, `MEDIUM`, `HIGH`, `CRITICAL`; default `HIGH,CRITICAL`). The reports and counts keep every level.
- Both scans also run in dry runs (from 2.4.1): they only read what's installed, so every run has both reports.
- Vulnerabilities are reported but never block the run. Before upgrading, the outdated formulae are checked with `brew vulns` and those with known vulnerabilities in the installed version are listed. Upgrades aren't held back: a vulnerable installed version is a reason to upgrade, and the new version's status is only known once it's installed. The scan after the upgrade shows what remains.
- Deprecated and disabled formulae and casks come from `brew info --json=v2 --installed` and are listed in the run summary and on the app's Doctor screen.
- `scripts/fix-vulnerabilities.sh` upgrades the formulae that usually carry the vulnerable dependencies, updates pip/urllib3, then scans again.
- In the app, **Scan Now** runs the same Grype and `brew vulns` commands and keeps the result in memory only. The Security tab can show either scanner or both, matched by advisory ID and aliases.

The parent-package mappings, a manual Cellar search and remediation tips are in [docs/VULNERABILITY_FIX_QUICKSTART.md](docs/VULNERABILITY_FIX_QUICKSTART.md). Grype setup is in [docs/SECURITY_SETUP_SUMMARY.md](docs/SECURITY_SETUP_SUMMARY.md).

## Notifications

Each run ends with one notification, sent only when `ENABLE_NOTIFICATIONS=true`. The LaunchAgent sets it; you can also set it in the config file (Settings → Updates in the app) or as an env var. The script records the choice in the run's summary (`notifications_enabled`).

Who shows it depends on whether the app is installed (`~/.brew_logs/.brew-updates-app` points at an existing app):

```mermaid
flowchart TB
    exit["Run ends<br/>(EXIT trap writes *.summary.json)"] --> enabled{"ENABLE_NOTIFICATIONS<br/>= true?"}
    enabled -- no --> none["No notification"]
    enabled -- yes --> installed{"App installed?"}
    installed -- yes --> running{"App running?"}
    running -- yes --> watch["App sees the new summary<br/>in ~/.brew_logs"]
    running -- no --> launch["open -g --env BREW_UPDATES_BACKGROUND_LAUNCH=1<br/>(starts the app without its window)"]
    launch --> watch
    watch --> post["App posts it<br/>app icon · click opens the run"]
    installed -- no --> osa["osascript notification<br/>Script Editor icon · not clickable"]
    launch -. "open fails" .-> osa
```

- **With the app:** one notification per run, with the app's icon, saying what happened ("Upgraded 3 packages", "Check finished: 2 packages can be upgraded", "Update failed"). Clicking it opens that run. The app only announces runs that finished in the last 15 minutes and never the same run twice. Runs started from the app don't show a banner while the app is in front, only in Notification Center.
- **Without the app** (script only, or Linux): a plain `osascript` notification from Script Editor, not clickable. Sound is Glass when the run succeeded, Basso for cancelled runs and problems. Linux gets no notification.

## The Brew Updates app

A native SwiftUI app in [`app/`](app/) with a menu bar extra and a main window. It never upgrades packages itself. **Update All**, **Check for Updates** and **Upgrade Selected** all launch the deployed script, so every run from the app gets the same lock, logs and summary as a scheduled run, and updates and upgrades get the same backup. A check takes no backup.

<table>
  <tr>
    <td align="center"><a href="docs/images/screenshots/dashboard.png"><img src="docs/images/screenshots/dashboard.png" alt="Dashboard screen" width="260"></a><br/><sub><b>Dashboard</b></sub></td>
    <td align="center"><a href="docs/images/screenshots/installed.png"><img src="docs/images/screenshots/installed.png" alt="Installed screen" width="260"></a><br/><sub><b>Installed</b></sub></td>
    <td align="center"><a href="docs/images/screenshots/runs.png"><img src="docs/images/screenshots/runs.png" alt="Runs screen" width="260"></a><br/><sub><b>Runs</b></sub></td>
  </tr>
  <tr>
    <td align="center"><a href="docs/images/screenshots/security.png"><img src="docs/images/screenshots/security.png" alt="Security screen" width="260"></a><br/><sub><b>Security</b></sub></td>
    <td align="center"><a href="docs/images/screenshots/doctor.png"><img src="docs/images/screenshots/doctor.png" alt="Doctor screen" width="260"></a><br/><sub><b>Doctor</b></sub></td>
    <td align="center"><a href="docs/images/screenshots/backups.png"><img src="docs/images/screenshots/backups.png" alt="Backups screen" width="260"></a><br/><sub><b>Backups</b></sub></td>
  </tr>
</table>

### Finding what to clean up or replace

`brew upgrade` keeps packages current but doesn't tell you which ones you've stopped using, which Homebrew is retiring, or which carry security problems an upgrade won't fix. The app puts those in one place:

| Question | Where the app answers it |
| --- | --- |
| What did I install myself, and when? | **Installed → Requested** lists only the packages you asked for (not dependencies), with the **Date Installed** column. Old tools you forgot about stand out here |
| What's left over? | Selecting a formula shows what it was **installed for**. One that nothing installed needs any more is flagged as a leftover (what `brew autoremove` would remove) |
| What is Homebrew retiring? | **Doctor** lists deprecated and disabled formulae and casks with the reason, the date and Homebrew's suggested replacement. Each run's summary lists them too. Deprecated packages still work but will be disabled; disabled ones can't be installed or upgraded |
| Which packages have security issues? | **Security** lists findings per Homebrew package, including vulnerable libraries bundled inside it. Findings with a fix mean upgrade; findings from `brew vulns` with no fix yet, or that keep coming back, point to a package worth replacing or removing |
| Which cask apps are gone? | **Doctor** flags casks whose app was deleted outside Homebrew, so the record can be cleared |

From **Installed** you can then uninstall a selection. The app warns when another package still needs it and never uses `--ignore-dependencies` or `--zap`. Security scanning covers formulae only (command-line tools and libraries); neither scanner checks cask apps.

### Screens

| Screen | What it shows / does |
| --- | --- |
| Dashboard | Last run, schedule, outdated count, Grype and `brew vulns` counts side by side, open doctor issues, system and app versions. Numbers share one colour scale (green fine, orange worth a look, red fix soon) |
| Installed | Formulae and casks with dependencies. Pin/unpin, exclude, upgrade selected, uninstall (dependency-aware). Cask apps found on disk; `auto_updates` casks show the app's own version |
| Runs | Every run's summary and log, plus live output with Stop for runs started in the app |
| Security | Findings from either scanner or both (Found By column), severity filter that says what it hides, a per-scanner trend chart with a date range, fix-available age, Scan Now |
| Doctor | Each `brew doctor` warning explained with copyable fixes, history across runs, Check Now, plus the app's own checks (missing cask apps, unreadable casks, deprecated or disabled packages with reason and replacement) |
| Backups | Compare a Brewfile backup with what's installed or with the previous backup; restore missing taps, formulae and casks |
| Settings (⌘,) | Schedule on/off, time and days, run flags (rewrites the plist, then reloads). Every `~/.brew_update_config` setting |
| Menu bar / Dock | Warning icon after a failed run; Dock badge with the update count |
| Run menu | Check for Updates (⇧⌘U), Update All… (⌘U) and Stop (⌘.), also on the toolbar as separate Check for Updates and Update All buttons. Check for Updates runs the script with `--check`: `brew update`, then the outdated list, scans and `brew doctor`, without upgrading anything |
| Help | A separate Help window (⌘?) explaining each screen |
| Sidebar footer | App icon, app and script versions; click for About |

```mermaid
sequenceDiagram
    participant U as User
    participant A as Brew Updates app
    participant S as brew-updates.sh
    participant L as ~/.brew_logs
    U->>A: Update All
    A->>A: Check SystemStatus.minimumScriptVersion
    A->>S: --yes --no-color, BREW_UPDATE_TRIGGER=app
    S->>L: acquire lock, write log
    S-->>A: stdout (live output)
    U-->>A: Stop (optional) sends SIGINT
    S->>L: write summary.json, release lock
    L-->>A: DirectoryWatcher sees new files
    A->>A: refresh Runs, Security, Doctor
```

**Rules the app follows:**

- It calls only its **installed** script (`~/Library/Application Support/Brew Updates/brew-updates.sh`, which it installs from its bundle at launch and which is where the LaunchAgent points) and reads run data only from `*.summary.json` ([schema](docs/run-summary-schema.md)).
- Every `brew` call sets `HOMEBREW_NO_AUTO_UPDATE=1` and uses the LaunchAgent's PATH (`BrewService.searchPath`).
- Restores and uninstalls take the script's run lock. Password prompts use the bundled askpass dialog for `sudo -A`.
- Schedule changes back up the plist and reload it, but never while a run holds the lock.

Code layout (`Models/` → `Services/` → `AppModel` → `Views/`), the Xcode workflow and a SwiftUI walkthrough are in [app/GUIDE.md](app/GUIDE.md).

## App updates

The app updates itself with [Sparkle](https://sparkle-project.org), the standard updater for Mac apps distributed outside the App Store. Once a day it reads the update feed (`appcast.xml`) attached to the latest GitHub release. When there's a newer version it shows the release notes and installs it on request; **Settings → About** turns daily checks off or lets updates download and install in the background, and **Check for App Updates…** (Brew Updates menu or menu bar menu) checks right away.

```mermaid
sequenceDiagram
    participant A as Brew Updates app
    participant G as GitHub Releases
    participant U as User
    A->>G: Daily: fetch latest appcast.xml
    G-->>A: Newest version, notes, DMG link, EdDSA signature
    A->>U: Update window with release notes
    U->>A: Install Update
    A->>G: Download DMG
    A->>A: Check EdDSA signature + same Developer ID team
    A->>A: Replace app, relaunch
    A->>A: Install the bundled script if it changed
```

- An update is installed only when its EdDSA signature matches the public key built into the app and the new app is signed by the same Developer ID team, so only the maintainer's releases are accepted.
- Each app version carries its own update script, which the app installs at launch, so scheduled runs use the new script from then on.
- A run started from the app holds the relaunch until it finishes. Scheduled runs belong to launchd and aren't affected.
- Development builds (Debug) never update themselves.

## Data model: files on disk

Each run is identified by `RUN_ID = YYYYMMDD_HHMMSS`.

| Path | Written by | Contents |
| --- | --- | --- |
| `~/.brew_logs/brew_update_{RUN_ID}.log` | script | Main run log |
| `….upgrades.log` | script | Per-package upgrade output |
| `….doctor.log` | script | `brew doctor` report |
| `….security.log` / `.security.json` / `.security.detailed.log` | script | Grype table, raw JSON, file-path report |
| `….vulns.json` | script | `brew vulns --json` report |
| `….summary.json` | script (EXIT trap) | Run result for the app: [schema v1](docs/run-summary-schema.md) |
| `~/.brew_logs/.brew-updates.lock/` | script, app | Run lock (PID inside) |
| `~/.brew_logs/.brew-updates-app` | app | Path to the installed app; the script leaves notifications to it |
| `~/.brew_logs/launchagent.log`, `launchagent_error.log` | launchd | LaunchAgent stdout/stderr |
| `~/.brew_logs/schedule-wait.log` | script | Why a due scheduled run was put off (newest 200 lines) |
| `~/.brew_logs/.schedule-waiting` | script | `<epoch> network` or `<epoch> background-wake` while a due run is waiting: since when and why. The Dashboard shows it |
| `~/.brew_backups/brew_backup_{RUN_ID}` | script | Brewfile (`brew bundle dump`) |
| `~/.brew_update_config` | user, app | Settings (below) |
| `~/Library/LaunchAgents/com.jxman.brew-updates.plist` | setup.sh, app | Schedule. The app keeps a `.app-backup` |

Per-run files older than `LOG_RETENTION_DAYS` are deleted at the end of each run, and only the newest `MAX_BACKUP_COUNT` backups are kept.

## Configuration

`~/.brew_update_config` uses `KEY=value` lines. Values can be quoted and can end with a `# comment` (after a space). A full sample is in [examples/brew_update_config.example](examples/brew_update_config.example).

| Key | Default | Meaning |
| --- | --- | --- |
| `MAX_BACKUP_COUNT` | `5` | Brewfile backups to keep |
| `LOG_RETENTION_DAYS` | `30` | Delete per-run files older than this |
| `SKIP_CASKS_BY_DEFAULT` | `false` | Act as if `--skip-casks` was passed |
| `CLEANUP_BY_DEFAULT` | `true` | `false` acts as if `--skip-cleanup` was passed |
| `ENABLE_NOTIFICATIONS` | `false` | macOS notifications (the LaunchAgent sets `true`) |
| `SCHEDULE_TIMEZONE` | `local` | Time zone the scheduled time is in, e.g. `America/New_York`; `local` follows the Mac |
| `SECURITY_SCAN_ENABLED` | `true` | Run the Grype scan |
| `SECURITY_SCAN_SEVERITY` | `HIGH,CRITICAL` | Lowest level shown in the console and log, for both scans |
| `VULNS_SCAN_ENABLED` | `true` | Run the `brew vulns` scan |
| `EXCLUDED_FORMULAE` | empty | Space-separated exact names never upgraded |
| `EXCLUDED_CASKS` | empty | Same, for casks |

Exclusions match exact names (`node` doesn't exclude `node@20`), and pinned formulae are never upgraded either. If any name in an exclusion list fails validation, the whole list is ignored. `AUTO_UPGRADE`, `LOG_LEVEL` and `BACKUP_RETENTION_DAYS` are retired and ignored.

| Environment variable | Default | Meaning |
| --- | --- | --- |
| `BREW_UPDATE_TIMEOUT` | `300` | Per-command timeout (seconds) |
| `BREW_UPDATE_MAX_RETRIES` | `3` | Retry attempts for network operations |
| `BREW_UPDATE_TRIGGER` | `scheduled` (LaunchAgent) / `manual` | `trigger` label in the summary, e.g. `app` |
| `ENABLE_NOTIFICATIONS` | `false` | Same as the config key |
| `NO_COLOR` | unset | Disable colour |

## Project structure

```text
.
├── brew-updates.sh        # The update script (~1,950 lines)
├── scripts/
│   ├── setup.sh                # Deploy script to ~/bin, install/reload LaunchAgent (--reset-launchagent, --uninstall)
│   ├── uninstall.sh            # Remove script + LaunchAgent; --logs/--backups/--config/--all, --dry-run
│   ├── install-app.sh          # Build + sign the app into /Applications (--package → dist/ zip)
│   ├── release.sh              # Apple silicon Developer ID build, notarized DMG + signed appcast in dist/
│   ├── update-cask.sh          # Point the Homebrew cask (jxman/homebrew-tap) at a published release
│   ├── lib/sign-app.sh         # Hardened-runtime signing shared by install-app.sh and release.sh
│   ├── smoke-reopen.sh         # Check the installed app's window opens on an icon click after a background launch
│   └── fix-vulnerabilities.sh  # Upgrade formulae that carry vulnerable dependencies, rescan
├── app/
│   ├── project.yml             # XcodeGen source of truth (BrewUpdates.xcodeproj is generated, gitignored)
│   ├── BrewUpdates/
│   │   ├── App/                # @main entry point, AppDelegate
│   │   ├── State/              # AppModel (+ extensions), DoctorModel, SecurityScanModel, LiveRun
│   │   ├── Models/             # Pure data and parsing, no UI (unit-tested)
│   │   ├── Services/           # Files, brew, launchctl, notifications (unit-tested)
│   │   ├── Views/              # One folder per screen (Dashboard, Runs, …), plus Shared/
│   │   └── Resources/          # Assets.xcassets, brew-askpass.sh
│   ├── BrewUpdatesTests/       # Swift Testing, unhosted: Models/ and Services/ mirror the app, Support/ holds fixtures
│   ├── Icon/                   # AppIcon.svg + make-icon.sh
│   └── GUIDE.md                # Xcode workflow and SwiftUI walkthrough
├── docs/
│   ├── images/                 # README logo (rendered from app/Icon/AppIcon.svg), app screenshots, tour GIF, install/ pictures
│   ├── release-notes-template.md  # Install steps at the top of every GitHub release page (filled in by release.sh)
│   ├── run-summary-schema.md   # summary.json contract between script and app
│   ├── DEPLOYMENT.md           # LaunchAgent management, custom schedules, cron, uninstalling
│   ├── CONTRIBUTING.md
│   ├── PRE_COMMIT_SETUP.md
│   ├── SECURITY_SETUP_SUMMARY.md
│   └── VULNERABILITY_FIX_QUICKSTART.md
├── examples/                   # brew_update_config.example, LaunchAgent plist sample (superseded by setup.sh)
├── hooks/                      # pre-commit hooks: swiftlint.sh, ggshield.sh, check-executable.sh
├── .github/workflows/test.yml  # Syntax, ShellCheck, app build + tests
├── .pre-commit-config.yaml
├── CHANGELOG.md                # Script and app release history
└── CLAUDE.md
```

## Development

### Install from source

For the script on its own, or to build the app yourself:

```bash
git clone https://github.com/jxman/brew-updates.git
cd brew-updates

./scripts/setup.sh          # script → ~/bin, LaunchAgent (daily 3 AM), dirs, sample config
./scripts/install-app.sh    # optional: build the app into /Applications (+ Desktop alias)
```

`setup.sh` copies the script to `~/bin/` and creates `~/.brew_logs`, `~/.brew_backups` and a sample `~/.brew_update_config`. It installs the LaunchAgent (or keeps the existing one so a custom schedule survives), reloads it with `launchctl bootout` and `bootstrap`, checks the dependencies above and confirms the deployed checksum. See [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) for reinstalling, uninstalling and custom schedules. You can also run the script straight from the repo: `./brew-updates.sh --dry-run`.

`install-app.sh` builds with Xcode and signs with your Apple Development certificate (ad hoc if there's none), so the copy opens without a Gatekeeper prompt on the Mac that built it.

### Working on the code

```bash
# Script
bash -n brew-updates.sh && shellcheck --severity=warning brew-updates.sh scripts/*.sh
./brew-updates.sh --dry-run --verbose

# App
brew install xcodegen swiftlint
cd app && xcodegen generate && open BrewUpdates.xcodeproj      # ⌘R to run
xcodebuild -project BrewUpdates.xcodeproj -scheme BrewUpdates \
  -destination 'platform=macOS,arch=arm64' test
swiftlint lint --strict

# Hooks
pip install pre-commit && pre-commit install
```

- Use the default DerivedData location. A `-derivedDataPath` inside `~/Documents` makes `xctest` hang on a permission prompt.
- Run `xcodegen generate` again after adding or removing Swift files.
- Pre-commit runs ShellCheck, `bash -n`, SwiftLint, ggshield secret scanning, and merge-marker and large-file checks. Work happens directly on `main`. See [docs/PRE_COMMIT_SETUP.md](docs/PRE_COMMIT_SETUP.md).
- CI (`.github/workflows/test.yml`) checks syntax, runs ShellCheck on Ubuntu, and builds and tests the app on macOS.
- Contribution guidelines: [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md).

## Deployment

| Piece | Source | Deployed to | How |
| --- | --- | --- | --- |
| Script (scheduled and app runs) | `brew-updates.sh` | `~/Library/Application Support/Brew Updates/` | Bundled into the app by `install-app.sh`; the app installs it when it next opens if it differs |
| Script (command line) | `brew-updates.sh` | `~/bin/brew-updates.sh` | `./scripts/setup.sh` (backs up the old copy, verifies checksums) |
| Schedule | setup.sh, then adopted by the app | `~/Library/LaunchAgents/com.jxman.brew-updates.plist` | Kept across deploys. Edit it in the app's Settings, or `setup.sh --reset-launchagent` for daily 3 AM. A `com.user.brew-update` agent from before script 2.7.0 is moved to this label |
| App (release) | `app/` | GitHub release: DMG + `appcast.xml` | `./scripts/release.sh`, then `gh release create`; installed copies update through Sparkle. Steps in [Releasing the app](docs/DEPLOYMENT.md#releasing-the-app) |
| Homebrew cask | [jxman/homebrew-tap](https://github.com/jxman/homebrew-tap) `Casks/brew-updates.rb` | `brew install --cask jxman/tap/brew-updates` | `./scripts/update-cask.sh` after each GitHub release. `auto_updates true`, so `brew upgrade` leaves updating to the app |
| App (development) | `app/` | `/Applications/Brew Updates.app` | `./scripts/install-app.sh` (refuses to run while the app is open) |

Never edit an installed copy directly. Edit the source here, then run `install-app.sh` (and `setup.sh` if you use `~/bin`).

**Versions:** the script uses `SCRIPT_VERSION` (currently 2.10.0) and the app uses `MARKETING_VERSION` in `app/project.yml` (currently 1.13.0, tagged `app-vX.Y.Z`). Both are tracked in [CHANGELOG.md](CHANGELOG.md). The app checks `SystemStatus.minimumScriptVersion` and warns if the installed script is too old.

LaunchAgent management, custom schedules, cron and uninstalling are in [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md).

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Scheduled run didn't happen | `launchctl list com.jxman.brew-updates`, then `tail ~/.brew_logs/launchagent_error.log` |
| Exit code 5 | Another run (scheduled, app or terminal) is in progress. A stale lock clears itself |
| Network errors (exit 2) | `curl -I https://github.com https://formulae.brew.sh` (a Wi-Fi sign-in page breaks HTTPS even when ping works). Raise `BREW_UPDATE_MAX_RETRIES` / `BREW_UPDATE_TIMEOUT` |
| Disk space (exit 3) | `df -h $(brew --prefix)`, `brew cleanup --prune=all` |
| Scan skipped | `grype version`. Install with `brew install grype` |
| Grype's first scan is slow | It's downloading its vulnerability DB. Later scans use the cached copy |
| No notifications | System Settings → Notifications → Brew Updates (or Script Editor without the app); Focus mode; `ENABLE_NOTIFICATIONS` |
| Scheduled runs use an old script | Open the app: it installs its bundled script at launch. `~/bin` is updated separately by `./scripts/setup.sh` |
| No app update offered | **Settings → About** shows when it last checked; **Check Now** shows any error. Development builds don't update themselves |

For anything else, run `--dry-run --verbose` and read the run's `.log` and `.doctor.log`.

## Known constraints

- **macOS first.** Homebrew also runs on Linux, but the LaunchAgent, notifications, casks and the app are macOS-only, and a cross-platform app isn't planned. The script on its own is meant to run on Linux too (rename it without `.command` and schedule it with cron), but that path is untested.
- **Bash 3.2.** The LaunchAgent runs `/bin/bash`, so the script avoids associative arrays and `mapfile`.
- **Self-updating casks are skipped.** `auto_updates` casks aren't upgraded or counted as outdated. The app shows the app's own version for them instead.
- **Scans are snapshots.** The app hides findings for formulae that are no longer installed. Scan Now results aren't added to the trend chart.
- **Scanner false positives.** Grype sometimes misreads Homebrew version numbers, e.g. it ranks ImageMagick's `7.1.2-34` below `7.1.2` and reports CVE-2023-5341 ([anchore/grype#3865](https://github.com/anchore/grype/issues/3865)). Hide a specific match with an `ignore:` rule (vulnerability + package name) in `~/.grype.yaml`, which Grype reads on every scan, and remove it once Grype is fixed.
- **No bottle provenance check.** `brew verify <formula>` can check a bottle's build attestation, but it downloads the bottle and needs the GitHub CLI signed in, so runs don't call it. Use it by hand when you want to check a specific formula.
- **Apple silicon only.** The app is built for Apple silicon; macOS 26 is the last release for Intel Macs. The script itself runs on either.

## Roadmap

Shipped work is listed in [CHANGELOG.md](CHANGELOG.md). The full list of ideas under consideration, with status, is in [docs/ROADMAP.md](docs/ROADMAP.md). Open ideas:

- **Config commands** for the script: `--check-config` (report invalid values, which `load_config` currently skips silently) and `--show-config` (the merged settings from defaults, config file and env vars).
- **Package statistics**: which packages update most often or fail repeatedly, from the run summaries the app already reads.
- **Brewfile history in git**: optionally commit each backup Brewfile to a local repo, so changes over time can be diffed.

Python/uv updates are deliberately out of scope here and belong in a separate script.

---

_Maintained by John Xanthopoulos · [MIT License](LICENSE)_
