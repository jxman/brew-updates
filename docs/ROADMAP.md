# Roadmap

Ideas under consideration, not commitments. Shipped work is in [CHANGELOG.md](../CHANGELOG.md).
Several entries come from a review of Homebrew's official GUI, [Homebrew/BrewUI](https://github.com/Homebrew/BrewUI)
(reviewed 2026-12-15).

> **License note:** BrewUI is AGPL-3.0. Borrow ideas and behaviour only; write our own code, so the
> AGPL terms don't extend to this repo.

Status: `idea` (not started) · `blocked` (needs something first) · `next` (planned) · `done`

## Security and privilege

| Item | Status | Notes |
| --- | --- | --- |
| Askpass only runs under sudo | done | `brew-askpass.sh` exits unless its parent is sudo (name `sudo`, uid 0), so another process can't launch it to read the typed password. Test: `AskpassScriptTests` |
| Touch ID for sudo | blocked | Detect an uncommented `auth sufficient pam_tid.so` in `/etc/pam.d/sudo_local` or `/etc/pam.d/sudo` and leave `SUDO_ASKPASS` unset so sudo can use Touch ID (`pam_tid` skips its UI in askpass mode). **Blocked on a pseudo-terminal:** `ProcessStream` and `ProcessRunner` use pipes and null stdin, and sudo without a terminal and without `-A` fails with "a terminal is required". Needs a pty-backed launch first. Do not drop askpass without one |
| Dismiss the password dialog when a brew command is cancelled | idea | The dialog is `osascript` exec'd by the script, so it outlives a cancelled run. Needs a watcher without writing the password anywhere |

## New screens

| Item | Status | Notes |
| --- | --- | --- |
| Services screen | idea | `brew services info --json`: status, pid, exit code, log paths, start/stop/restart. Only offer controls for services the user can control without elevating (not root, not `/Library/LaunchDaemons`). Fits beside the LaunchAgent code and reuses `ProcessRunner` |
| Clean Up preview | idea | Run `brew cleanup --dry-run` each time the sheet opens (changes nothing, runs outside the run lock), show Homebrew's own sizes and any unparsed line verbatim, and make the Clean Up button run the same flags as the preview. Could be a Dashboard card or a button on Backups |
| Discover and install from the app | idea | Catalogue and install analytics (30/90 days) from formulae.brew.sh. Moves the app toward a full package manager, so decide scope first. If built: ETag caching, in-flight request coalescing, stale-while-revalidate; rebuildable data in `~/Library/Caches`, transcripts in `~/Library/Logs` |

## Robustness

| Item | Status | Notes |
| --- | --- | --- |
| "Last checked" only moves on success | idea | Keep a refresh failure visible until a fetch actually succeeds. Replaying cached data must not imply a successful check |
| Tolerant decoding | idea | Ignore unknown JSON keys, never silently default a required value, skip malformed list entries and count them instead of failing the whole decode |
| Merge duplicate in-app commands | idea | A serial command queue that coalesces requests with the same operation ID, so a double-clicked button runs once. `RunLock` covers other processes, not the same app |

## Usability

| Item | Status | Notes |
| --- | --- | --- |
| Copy command | idea | Show the equivalent Terminal command for pin, uninstall and restore, without parse-only flags such as `--json=v2`. Matches the copy-to-clipboard Doctor fixes |
| `brew.env` guidance | idea | A note in Settings and `app/GUIDE.md`: shell exports and aliases don't reach scheduled runs; `~/.homebrew/brew.env` does |
| Live ANSI colour console | idea | Only if the app ever shows live brew output in colour. Turn SGR codes into styled spans and drop cursor and control sequences so they never show as garbage |

## Testing

| Item | Status | Notes |
| --- | --- | --- |
| UI tests against a fake brew | idea | A stub `brew` and XCUITests would catch layout regressions like the 960 × 652 minimum-size problem (`app/GUIDE.md` concept 34). Large setup cost |

## From the README

| Item | Status | Notes |
| --- | --- | --- |
| Config commands | idea | `--check-config` (report invalid values, which `load_config` skips silently) and `--show-config` (merged settings from defaults, config file and env vars) |
| Package statistics | idea | Which packages update most often or fail repeatedly, from the run summaries the app already reads |
| Brewfile history in git | idea | Optionally commit each backup Brewfile to a local repo so changes can be diffed |

## Considered and rejected

- **BrewUI's multi-package SwiftPM layout and Clean Architecture layering.** Our `Models/` → `Services/` → `State/` → `Views/` layout is simpler and fits a single app.
- **A self-upgrade helper executable.** Sparkle already does this.
- **"Default prefixes only".** The script handles custom prefixes; keep that.
- **Python/uv updates.** Out of scope; they belong in a separate script.
