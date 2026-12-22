# Roadmap

Ideas under consideration, not commitments. Shipped work is in [CHANGELOG.md](../CHANGELOG.md).
Several entries come from a review of Homebrew's official GUI, [Homebrew/BrewUI](https://github.com/Homebrew/BrewUI)
(reviewed 2026-12-15).

> **License note:** BrewUI is AGPL-3.0. Borrow ideas and behaviour only; write our own code, so the
> AGPL terms don't extend to this repo.

Status: `idea` (not started) · `blocked` (needs something first) · `done`
Priority: **High** (helps every run), **Medium** (cheap or useful to some), **Low** (only matters in some setups)

## Suggested order

Ranked by how much each item helps the way the app is actually used: a scheduled update script with a
window that reports on it. Features that only matter when you run certain packages rank lower.

1. **"Last checked" only moves on success** (High). It affects every scheduled run and the Dashboard
   status, and fits the stop-warning work already shipped in 1.13.0.
2. **Tolerant decoding** (Medium). Protects every screen from brew output changing under it.
3. **`brew.env` guidance** (Medium). Documentation only; explains why shell exports don't reach scheduled runs.
4. **Copy command** (Medium). Small, and matches the copy-to-clipboard Doctor fixes.
5. **Config commands** (Medium). `--check-config` fixes silent skipping of invalid values.
6. **Pseudo-terminal launch, then Touch ID** (Medium, bigger). Only worth it if Touch ID for the
   uninstall dialog matters; see below.
7. Everything else is Low and waits for a real need.

## Security and privilege

| Item | Priority | Status | Notes |
| --- | --- | --- | --- |
| Askpass only runs under sudo | — | done | `brew-askpass.sh` exits unless its parent is sudo (name `sudo`, uid 0), so another process can't launch it to read the typed password. Test: `AskpassScriptTests` |
| Touch ID for sudo | Medium | blocked | Detect an uncommented `auth sufficient pam_tid.so` in `/etc/pam.d/sudo_local` or `/etc/pam.d/sudo` and leave `SUDO_ASKPASS` unset so sudo can use Touch ID (`pam_tid` skips its UI in askpass mode). **Blocked on a pseudo-terminal:** `ProcessStream` and `ProcessRunner` use pipes and null stdin, and sudo without a terminal and without `-A` fails with "a terminal is required". Needs a pty-backed launch first (which also means stripping brew's ANSI colour and progress output). Do not drop askpass without one. The dialog only appears on uninstalls and restores with a sudo step, so the benefit is small |
| Dismiss the password dialog when a brew command is cancelled | Low | idea | The dialog is `osascript` exec'd by the script, so it outlives a cancelled run. Needs a watcher without writing the password anywhere |

## Robustness

| Item | Priority | Status | Notes |
| --- | --- | --- | --- |
| "Last checked" only moves on success | High | idea | Keep a refresh failure visible until a fetch actually succeeds. Replaying cached data must not imply a successful check |
| Tolerant decoding | Medium | idea | Ignore unknown JSON keys, never silently default a required value, skip malformed list entries and count them instead of failing the whole decode |
| Merge duplicate in-app commands | Low | idea | A serial command queue that coalesces requests with the same operation ID, so a double-clicked button runs once. `RunLock` already covers other processes |

## Usability

| Item | Priority | Status | Notes |
| --- | --- | --- | --- |
| `brew.env` guidance | Medium | idea | A note in Settings and `app/GUIDE.md`: shell exports and aliases don't reach scheduled runs; `~/.homebrew/brew.env` does |
| Copy command | Medium | idea | Show the equivalent Terminal command for pin, uninstall and restore, without parse-only flags such as `--json=v2`. Matches the copy-to-clipboard Doctor fixes |
| Live ANSI colour console | Low | idea | Only if the app ever shows live brew output in colour (it would come with the pty work). Turn SGR codes into styled spans and drop cursor and control sequences so they never show as garbage |

## New screens

Both screens below were checked against the maintainer's own Mac on 2026-12-15 and would be nearly empty there,
so they are Low. A mock of Services is in the conversation history, not the repo.

| Item | Priority | Status | Notes |
| --- | --- | --- | --- |
| Clean Up preview | Low | idea | Run `brew cleanup --dry-run` each time a sheet opens (changes nothing, runs outside the run lock), show Homebrew's own sizes and any unparsed line verbatim, and make the Clean Up button run the same flags as the preview. **Why Low:** the script already cleans up on every run (`CLEANUP_BY_DEFAULT`), and `brew cleanup --dry-run` printed nothing here, so the preview would almost always say "Nothing to clean up". It matters for people who turn script cleanup off, or if the script records "freed X GB" per run (a separate feature) |
| Services screen | Low | idea | `brew services info --json`: status, pid, exit code, log paths, start/stop/restart. Only offer controls for services the user can control without elevating (not root, not `/Library/LaunchDaemons`), with a copyable `sudo` command for the rest. **Why Low:** only formulae that define a service appear (databases, web servers, dnsmasq), and `brew services list` printed nothing here. Raise it if you start running local services. Worth testing first whether `brew upgrade` restarts a running service cleanly |
| Discover and install from the app | Low | idea | Catalogue and install analytics (30/90 days) from formulae.brew.sh. Moves the app toward a full package manager, so decide scope first. If built: ETag caching, in-flight request coalescing, stale-while-revalidate; rebuildable data in `~/Library/Caches`, transcripts in `~/Library/Logs` |

## Testing

| Item | Priority | Status | Notes |
| --- | --- | --- | --- |
| UI tests against a fake brew | Low | idea | A stub `brew` and XCUITests would catch layout regressions like the 960 × 652 minimum-size problem (`app/GUIDE.md` concept 34). Large setup cost |

## From the README

| Item | Priority | Status | Notes |
| --- | --- | --- | --- |
| Config commands | Medium | idea | `--check-config` (report invalid values, which `load_config` skips silently) and `--show-config` (merged settings from defaults, config file and env vars) |
| Package statistics | Low | idea | Which packages update most often or fail repeatedly, from the run summaries the app already reads |
| Brewfile history in git | Low | idea | Optionally commit each backup Brewfile to a local repo so changes can be diffed |

## Considered and rejected

- **BrewUI's multi-package SwiftPM layout and Clean Architecture layering.** Our `Models/` → `Services/` → `State/` → `Views/` layout is simpler and fits a single app.
- **A self-upgrade helper executable.** Sparkle already does this.
- **"Default prefixes only".** The script handles custom prefixes; keep that.
- **Python/uv updates.** Out of scope; they belong in a separate script.
