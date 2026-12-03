# Brew Updates App — Xcode & SwiftUI Guide

A working guide to the SwiftUI app in `app/`: how to open and run it in Xcode, when to use
Xcode versus the terminal, and the SwiftUI concepts the code uses, each pointing at the file
where it appears.

## Contents

- [How the pieces fit](#how-the-pieces-fit)
- [First-time setup](#first-time-setup)
- [Working in Xcode](#working-in-xcode)
- [When to use Xcode vs. the terminal](#when-to-use-xcode-vs-the-terminal)
- [SwiftUI concepts used in this app](#swiftui-concepts-used-in-this-app)
- [Trying the actions safely](#trying-the-actions-safely)
- [Things to try](#things-to-try)
- [Troubleshooting](#troubleshooting)

## How the pieces fit

```mermaid
flowchart LR
    agent["LaunchAgent<br/>(3 AM)"] --> script["Application Support/Brew Updates/<br/>brew-updates.sh<br/>(installed by the app)"]
    script --> logs["~/.brew_logs<br/>*.log, *.summary.json, *.security.json, *.vulns.json"]
    subgraph app["Brew Updates app"]
        services["Services/<br/>RunStore, BrewService, SystemStatus,<br/>ScriptRunner, ConfigEditor,<br/>LaunchAgentService, BackupStore"] --> model["AppModel + LiveRun<br/>+ DoctorModel<br/>(shared state)"]
        model --> views["Views/<br/>Dashboard, Installed, Runs, Security,<br/>Doctor, Backups, Settings, menu bar"]
        views -- "Update, Check, Upgrade,<br/>Pin, Exclude, Restore,<br/>Save settings" --> model
    end
    logs --> services
    brew["brew info / pin / unpin / doctor"] <--> services
    plist["LaunchAgent plist<br/>+ ~/.brew_update_config"] <--> services
    services -- "launchctl bootout/bootstrap,<br/>enable/disable" --> agent
    services -- "runs with --yes --no-color<br/>(live output)" --> script
```

The app never upgrades anything itself: **Update All**, **Check for Updates** and **Upgrade** all run the
same deployed script the LaunchAgent uses, so every run gets the same logs, summary
and run lock, and updates and upgrades the same backup. The only direct changes are `brew pin`/`unpin`, the settings in
`~/.brew_update_config` (exclusions and the Settings window), and the LaunchAgent's schedule.

| Folder | What lives there | Has UI code? |
|--------|------------------|--------------|
| `BrewUpdates/App/` | The `@main` entry point (scenes) and `AppDelegate` (Quit confirmation, notification clicks, reopening the window) | Scenes only |
| `BrewUpdates/State/AppModel.swift` | The single shared state object the screens read, and the actions (run, stop, pin, exclude) | No (but drives the UI) |
| `BrewUpdates/State/AppModel+*.swift` | The model split by topic: restore and uninstall (`+Packages`), notifications, sidebar sections | No |
| `BrewUpdates/State/LiveRun.swift`, `DoctorModel.swift`, `SecurityScanModel.swift` | A run started from the app, brew doctor reports plus Check Now, and Scan Now | No |
| `BrewUpdates/Models/` | Plain data types and parsers (run summary, logs, schedule, grype and brew vulns reports) | No |
| `BrewUpdates/Services/` | Talking to the system: files, `brew`, `launchctl`, notifications | No |
| `BrewUpdates/Views/<Screen>/` | SwiftUI screens, one folder per sidebar screen (Dashboard, Runs, Security, …) plus MenuBar, Settings and Help | Yes |
| `BrewUpdates/Views/Shared/` | `ContentView` (the window's sidebar and detail), `Components` (cards, badges), `SidebarFooter` | Yes |
| `BrewUpdates/Resources/` | `Assets.xcassets` (icon, colors) and `brew-askpass.sh` | — |
| `BrewUpdatesTests/` | Unit tests: `Models/` and `Services/` mirror the app's folders with one `<File>Tests.swift` per source file; `Support/` holds shared fixtures and `TemporaryHome` | No |
| `Icon/` | The app icon's SVG source and `make-icon.sh`, which renders it into the asset catalog | — |
| `project.yml` | XcodeGen definition the Xcode project is generated from | — |

Keeping parsing and file access out of the views is deliberate: that code is testable without
launching the app, and the views stay focused on layout.

## First-time setup

```bash
brew install xcodegen swiftlint     # once
cd app
xcodegen generate                   # creates BrewUpdates.xcodeproj (not committed to git)
open BrewUpdates.xcodeproj
```

Re-run `xcodegen generate` whenever files are **added, removed or renamed**, or after
`project.yml` changes. Xcode notices the regenerated project and reloads it.

> **Don't change build settings in Xcode's project editor.** The next `xcodegen generate`
> overwrites them. Make setting changes in `project.yml` instead.

### Installing a copy to use day to day

`./scripts/install-app.sh` (from the repo root) builds a Release version, copies it to
`/Applications/Brew Updates.app` and adds a Desktop alias. Run it again after changing the
app; it asks you to quit the installed copy first. Keep using ⌘R in Xcode while developing,
but don't leave both copies open: you'd get two menu bar icons, and both copies would show
each run's notification.

**Versions.** The version is `MARKETING_VERSION` in `app/project.yml` (1.0.0). Bump it when
you release something (1.1.0 for features, 1.0.1 for fixes), add a CHANGELOG entry, and tag
the commit `app-v1.1.0`. The build number is set by `install-app.sh` to the git commit count,
so the Dashboard's "1.0.0 (36)" tells you exactly which commit you're running. Builds run from
Xcode say "development build" instead.

**Signing.** `install-app.sh` signs with your free Apple Development certificate. The first
time, macOS may ask whether codesign can use its key: choose **Always Allow**. A stable
signature means macOS remembers permissions such as notifications across updates.

**Another Mac.** `./scripts/install-app.sh --package` makes `dist/Brew-Updates-<version>-<build>.zip`
without touching the installed copy. On the other Mac, unzip it into /Applications and
right-click › **Open** the first time: it isn't notarized, so a plain double-click is blocked.

## Working in Xcode

### The window at a glance

- **Navigator** (left, ⌘0): the file tree. ⌘1 shows files; ⌘⇧O opens any file by name.
- **Editor** (centre): code. Option-click any symbol for its documentation.
- **Canvas** (right of editor, ⌥⌘↩): live SwiftUI previews.
- **Debug area** (bottom, ⌘⇧Y): console output from `print()` and runtime warnings.
- **Toolbar**: the scheme (`BrewUpdates`) and destination (`My Mac`) next to the ▶ button.

### Everyday shortcuts

| Action | Shortcut | Notes |
|--------|----------|-------|
| Build | ⌘B | Compile only; errors show inline and in the Issue navigator (⌘5) |
| Run | ⌘R | Builds, then launches the app. A mug icon appears in the menu bar |
| Stop | ⌘. | Quits the running app |
| Test | ⌘U | Runs `BrewUpdatesTests`; results in the Test navigator (⌘6) |
| Clean build folder | ⌘⇧K | Use when the build acts strangely |
| Show/refresh preview | ⌥⌘↩ / ⌥⌘P | Preview the open SwiftUI file |
| Open quickly | ⌘⇧O | Jump to any file or type |

### Previews

Every screen file ends with a `#Preview { ... }` block. Open, say,
`Views/Dashboard/DashboardView.swift` and press ⌥⌘↩: the canvas renders the view, and edits to the
layout update it within a second or two. Previews here use a real `AppModel()`, so they show
your actual runs and packages. If a preview stops updating, press ⌥⌘P.

### Debugging

- Click a line number to set a **breakpoint** (blue arrow). Run with ⌘R; when execution
  stops there, hover over variables or type `po someVariable` in the console.
- `print("…")` output appears in the debug area.
- Purple runtime warnings (for example "Publishing changes from background threads") point
  at concurrency mistakes. Treat them as bugs.

## When to use Xcode vs. the terminal

| Task | Where | Why |
|------|-------|-----|
| Writing and changing code | Either (Claude edits files from the terminal) | Files are plain Swift; Xcode picks up changes on disk |
| Adding/removing files | Terminal: `xcodegen generate` | The project file is generated |
| Checking it compiles, running tests | Terminal: `xcodebuild … test` (what Claude runs) or ⌘U | Same result |
| **Seeing the app run** | **Xcode: ⌘R** | Launches it with the debugger attached |
| **Tweaking layout and visuals** | **Xcode: previews** | Instant visual feedback |
| Stepping through a bug | Xcode: breakpoints | The debugger is in Xcode |
| Build settings, signing | `project.yml`, then regenerate | Xcode edits would be overwritten |
| Committing | Terminal | Pre-commit hooks (SwiftLint, ShellCheck, ggshield…) run on `git commit` |

**In practice:** Claude makes changes and verifies them from the terminal. You switch to
Xcode to press ⌘R and look, or to use previews when you want to adjust how something looks.

Terminal equivalents (useful for scripts):

```bash
cd app
xcodebuild -project BrewUpdates.xcodeproj -scheme BrewUpdates -destination 'platform=macOS,arch=arm64' build
xcodebuild -project BrewUpdates.xcodeproj -scheme BrewUpdates -destination 'platform=macOS,arch=arm64' test
swiftlint lint --strict
```

## SwiftUI concepts used in this app

Read these roughly in order; each builds on the previous one.

### 1. Views are values that describe the UI

A view is a `struct` conforming to `View` with a `body` describing what to show. SwiftUI calls
`body` again whenever the data it depends on changes. You never update the screen by hand.

```swift
struct StatusBadge: View {          // Views/Shared/Components.swift
    let status: RunStatus
    var body: some View {
        Label(status.title, systemImage: status.systemImage)
            .foregroundStyle(status.color)
    }
}
```

`some View` means "some specific view type the compiler works out". You don't have to spell
out the nested type.

### 2. Modifiers wrap views, and order matters

`.padding()`, `.background(...)` and `.font(...)` each return a *new* view wrapping the old one.
`.padding().background(.red)` colours the padded area; `.background(.red).padding()` colours
only the content and pads outside it. See `Card` in `Views/Shared/Components.swift`.

### 3. Layout containers

`VStack`/`HStack` stack views vertically or horizontally, `Spacer()` pushes them apart, `Grid`
aligns rows and columns (the System card in `DashboardView`), and `LazyVGrid` flows cards into
as many columns as fit (the dashboard cards).

When the built-in containers don't fit, you can write your own `Layout`. `FlowLayout`
(`Components.swift`) wraps the run header's pills onto a new line like words in a paragraph:
`sizeThatFits` reports how big it is for the offered width, and `placeSubviews` positions each
child.

`.fixedSize(horizontal: false, vertical: true)` lets a `Text` grow taller instead of wider, so a
long package list wraps instead of pushing buttons off the edge.

Some SwiftUI controls are AppKit controls underneath and don't always resize when their
contents change. The log tabs in `RunDetailView` kept the width of the first run shown, so a
run with more log files got tabs squeezed to "Ma…". `.id(run.viewableLogs)` fixes it: a
different set of tabs counts as a different view, so SwiftUI builds a fresh control.

### 4. `@State`: data a view owns

`@State` stores values that belong to one view and survive re-renders, such as the search text
and filter in `InstalledView`. Changing one re-renders the view. Mark them `private`.

### 5. Bindings (`$`): letting a control edit state

`TextField("…", text: $searchText)` passes a **binding**, a two-way connection, so the text
field can both read and write `searchText`. The `$` prefix makes a binding from a `@State`
property. Custom bindings with `Binding(get:set:)` appear in `LogView` (level toggles) and
`SecurityView` (severity toggles).

### 6. `@Observable` models shared through the environment

`AppModel` is an `@Observable` class holding the app-wide data. It's created once in
`BrewUpdatesApp` with `@State` and injected with `.environment(model)`. Any view reads it with:

```swift
@Environment(AppModel.self) private var model
```

SwiftUI records which properties each view's `body` actually reads and re-renders only those
views when they change. To make a binding into the model (as `ContentView` does for the
sidebar selection), wrap it with `@Bindable var model = model`.

### 7. Derived data as computed properties

Instead of storing filtered lists, views compute them, for example `rows` in `InstalledView`
and `outdatedPackages` in `AppModel`. Computed values can't go stale because they're
recalculated from the source data on every render.

The exception is work the table would repeat for every row. `InstalledView`'s `dependents`
(who needs each formula, for the "Needed by" pill) is `@State`, rebuilt by
`.onChange(of: model.installed, initial: true)`: once when the screen appears (`initial: true`)
and again only when the package list changes.

### 8. Lists, tables and identity

`List`, `ForEach` and `Table` need to tell rows apart, so the models conform to `Identifiable`
(an `id` property). `Run.id` is the run timestamp; `InstalledPackage.id` is `formula:name`.
Stable IDs let SwiftUI animate and keep selection correctly. `Table` with `sortOrder:` gives
clickable, sortable column headers (`InstalledView`, `SecurityView`). A sortable column's
`value:` key path must be `Comparable`, which an optional isn't, so `SecurityView`'s Fix Available
column sorts on `fixAvailableSortKey` (a plain `Date`) and displays the optional date itself.
`.help("…")` on a view adds the hover tooltip.

### 9. Async work: `async`/`await` and `.task`

Loading data (reading files, running `brew`) is `async` so the UI never freezes.
`.task { await model.start() }` starts work when a view appears and cancels it when the view
disappears. `.task(id: selectedRunID)` reruns whenever the id changes (`SecurityView`).
`async let` in `AppModel.refresh()` runs several loads at the same time.

### 10. `@MainActor` and `Sendable`

UI state must only change on the main thread. `@MainActor` on `AppModel` makes the compiler
enforce that. Background work happens in `Services/` (plain structs marked `Sendable`, safe to
pass between threads) and hands results back to the model. Swift 6 checks this at compile
time, so data races show up as build errors instead of random crashes.

### 11. `@ViewBuilder` and generic containers

`@ViewBuilder` lets a function or property return different views from an `if`/`switch`
(`ContentView.detail(for:)`). `Card<Content: View>` takes a `@ViewBuilder` closure so it can
wrap any content, just like `VStack { … }`.

### 12. Navigation and scenes

- `NavigationSplitView` gives the sidebar-plus-detail layout (`ContentView`).
- `HSplitView` is the resizable list and detail split in `RunsView`.
- `.inspector` is the collapsible details panel on the right of `InstalledView`.
- An `App` is made of **scenes**: here a `Window` and a `MenuBarExtra`
  (`BrewUpdatesApp.swift`). Both share one `AppModel`, so the menu bar and window always agree.

### 13. Streaming results with `AsyncStream` and `for await`

A run produces output for minutes, so `ScriptRunner.launch` can't just return a value at the
end. Instead it returns an `AsyncStream<ScriptEvent>`: a sequence whose elements arrive over
time. `AsyncStream.makeStream` gives a stream plus a *continuation*; the background reader
calls `continuation.yield(.output(lines))` for each batch of lines it reads and `finish()`
at the end. Lines are sent in batches, not one by one, because brew can print faster than
the screen redraws. Updating the UI per line triggers Xcode's "onChange … tried to update
multiple times per frame" warning. On the other
side, `AppModel.start(_:)` loops with:

```swift
for await event in launched.events {   // suspends until the next line arrives
    switch event { ... }
}
```

The loop doesn't block the UI: while it waits, the main thread keeps drawing.

### 14. A second `@Observable` object for fast-changing data

`LiveRun` gets a new line many times a second. If those lines lived on `AppModel`, every view
that reads anything from the model could re-render. A separate `LiveRun` object means only
the views that read `run.lines` (the live output list) update per line.

### 15. Confirmation dialogs and alerts driven by state

Views don't "show" a dialog imperatively. `AppModel.pendingAction` holds the action waiting
for confirmation, and `ContentView` attaches:

```swift
.confirmationDialog(title, isPresented: …, presenting: model.pendingAction) { action in
    Button(action.title) { model.start(action) }
    Button("Cancel", role: .cancel) {}
}
```

Setting `pendingAction` from anywhere (the toolbar, the dashboard, the menu bar, the
Installed right-click menu) shows the same dialog. `.alert(…, presenting: model.actionError)`
works the same way for errors.

### 16. Multiple selection and context menus

`Table(rows, selection: $selection)` allows several selected rows when `selection` is a
`Set<ID>` instead of an optional single ID (`InstalledView`). `.contextMenu(forSelectionType:)`
builds the right-click menu from the rows it applies to. `PackageActions` is one view used in
both the context menu (where each `Button` becomes a menu item) and the inspector (where they
are regular buttons). SwiftUI adapts the same controls to where they're placed.

### 17. Scrolling to the newest line

`ScrollViewReader` gives a `proxy` that can scroll to any row by its `id`. `LiveRunView` calls
`proxy.scrollTo(last.id, anchor: .bottom)` in `.onChange(of: run.lines.count)`, so the list
follows the output unless **Follow output** is off. `Text(run.startedAt, style: .timer)` is a
label that counts up by itself, with no timer code needed.

### 18. Reaching AppKit when SwiftUI has no API

SwiftUI has no hook for "the user chose Quit". `@NSApplicationDelegateAdaptor` in
`BrewUpdatesApp.swift` plugs in a classic AppKit `AppDelegate`, whose
`applicationShouldTerminate` asks before quitting during a run and returns `.terminateLater`
until the script has stopped. The delegate owns `AppModel`, so the scenes and the quit
handling share one instance.

The delegate also handles `applicationShouldHandleReopen`, which AppKit calls when the app is
already running and its icon is clicked again (Dock, Finder, the Desktop alias). AppKit code
can't call `openWindow` from the environment, so `MenuBarLabel` hands SwiftUI's
`OpenWindowAction` to the delegate when it appears. The menu bar label exists for the app's
whole life, unlike the main window.

### 19. The Settings scene and tabs

`Settings { SettingsView() }` in `BrewUpdatesApp.swift` is a scene like `Window`, but macOS
adds **Settings…** (⌘,) to the app menu for it. Inside, `TabView` with `Tab("Schedule",
systemImage: …)` gives the icon tabs at the top, as in System Settings. Anywhere else,
`@Environment(\.openSettings)` gives an action that opens the window (the menu bar's
**Settings…** item and the dashboard's **Edit schedule…** link).

The **Uninstall** tab swaps its whole content once the job is done: `body` checks
`model.isUninstalled` and returns either the form or a "finished" view. Because `body` is
recomputed whenever an `@Observable` property it read changes, flipping that one flag is all it
takes to change screens; there is no navigation code.

### 20. Draft and original: editing with Save and Revert

Each settings tab keeps two copies in `@State`: `original` (what's on disk) and `draft` (what
the controls edit). Because the draft types (`ScheduleDraft`, `ConfigDraft`) are `Equatable`
structs, "unsaved changes" is simply `draft != original`, Revert is `draft = original`, and
Save writes the draft and reloads both. Value types make this easy: assigning a struct
copies it, so editing the draft can never change the original by accident.

`ConfigDraft.changes(from:)` compares the two and writes only the keys that changed, so lines
you edited by hand in the config file are left alone.

There is no Cancel button: a Settings window isn't a modal dialog, so closing it is how you
leave, and closing **discards unsaved changes**. macOS can keep the Settings window's views around
after it closes, so `@State` alone would bring the old draft back. `SettingsView` changes a
`session` UUID in `.onDisappear` (which fires when the window closes, not when switching tabs)
and puts `.id(session)` on the `TabView`. A new id means new views with new `@State` (see
section 26), so reopening loads fresh from disk. Switching tabs keeps your edits, because each
tab's `.task` only reloads when there are no unsaved changes.

### 21. `@Binding`: editing a parent's state from a child view

`ExclusionListEditor` (in `UpdateSettingsView.swift`) declares `@Binding var names`. The
parent passes `$draft.excludedFormulae`, and the child adds and removes names directly in
the parent's draft. `@State` *owns* data; `@Binding` *borrows* it.

Custom bindings appear again here: the time `DatePicker` edits a `Date`, but the draft stores
an hour and a minute, so `timeBinding` converts both ways. "Include casks" is a binding that
inverts `skipCasksByDefault`.

### 22. Links into the app: URL schemes and `.onOpenURL`

The app registers the `brewupdates://` scheme in its Info.plist (the `info:` block in
`project.yml`). When something opens such a link (`open "brewupdates://installed"` in
Terminal, or clicking one of the app's notifications), macOS hands it to the app and
`.onOpenURL` in `ContentView` receives it. `AppLink` turns the URL into a value (and rejects
anything malformed), and `AppModel.open(_:)` switches to the right screen. Parsing outside
the view keeps it testable (`AppLinkTests`).

The script learns where the app is from `~/.brew_logs/.brew-updates-app`, which the app
writes at launch. When that file points at an existing app, the script leaves the end-of-run
notification to the app (see 31).

### 23. `.task(id:)` with several inputs

`BackupsView` must recompare whenever the selected backup, the comparison mode, or the
"installed now" list changes. `.task(id:)` takes one `Hashable` value, so `DiffKey` bundles
all three into a small struct. Change any of them and SwiftUI cancels the old task and starts
a new one.

### 24. Small AppKit touches

`NSApp.dockTile.badgeLabel` puts the update count on the Dock icon (`MenuBarLabel`), and
`NSWorkspace.shared.activateFileViewerSelecting` reveals a file in Finder. SwiftUI covers
most of the UI; AppKit, the older macOS framework underneath, is still there for the rest.

### 25. Grouped detail screens and the clipboard

`DoctorIssueDetail` builds a readable detail pane from a few containers:

- `GroupBox("Title") { ... }` draws a labelled, rounded box ("What this means", "Suggested fixes").
- `DisclosureGroup("Homebrew's message", isExpanded: $showsMessage)` is a section the user
  can expand. The `@State` bool remembers whether it's open.
- `LazyVGrid` with `GridItem(.adaptive(minimum: 160))` wraps the affected package names onto
  as many rows as fit, like the dashboard cards.
- Copy buttons use `NSPasteboard` (AppKit's clipboard). The button briefly shows "Copied" by
  setting `@State copied = true`, then a `Task` sleeps 1.5 s and sets it back.

`DoctorModel` is a second `@Observable` object held by `AppModel` (`model.doctor`). Views read
`model.doctor.snapshots` and SwiftUI tracks it like any other property. The Doctor chart uses
`.interpolationMethod(.stepEnd)` so the issue count stays flat between reports instead of
sloping.

The Security chart fixes its axes instead of letting Charts fit them to the data:
`.chartXScale(domain: trendRange.domain(...))` always spans the whole chosen range,
`.chartXAxis` with `AxisMarks(values: .stride(by: .day))` puts one labelled tick on each day
(every 6 hours, week or 2 months for the other ranges), and `.chartYScale(domain: 0...max)`
starts at zero so a drop looks as big as it really is.

The chart has one line per scanner: `.foregroundStyle(by: .value("Scanner", ...))` splits the
marks into series and adds a legend, and `.chartForegroundStyleScale` picks each series' colour.
It lives in its own view, `SecurityTrendChart`, because SwiftLint caps a view's length. A child
view can read the same `AppModel` from the environment, so it needs no parameters.

Scan Now runs both scanners at once with `async let` (`SecurityScanModel.scanNow`): each
`async let` starts a child task immediately, and awaiting them together takes as long as the
slower one. Each scan's error is captured instead of thrown, so one failing doesn't lose the
other's result.

The range (24 Hours, 7 Days, 30 Days, 1 Year, All) comes from a `Picker` with
`.pickerStyle(.segmented)`, bound to a `@State` `TrendRange` enum. Its date math lives in
`Models/TrendRange.swift` so it can be unit-tested without the view. The axis marks are
different for each range, so `trendAxis` is marked `@AxisContentBuilder`: like `@ViewBuilder`,
it lets a `switch` return a different kind of content from each case.

### 26. Passing actions down, and `.id()` for a fresh view

The inspector's Dependencies section (`DependenciesSection.swift`) lists package names as
links, but selecting a row is `InstalledView`'s job: the table's `selection` is its `@State`.
So `InstalledView` passes a **closure** down, `select: (InstalledPackage) -> Void`, and each
link calls `select(package)`. The child doesn't need to know how selecting works (here it
also switches both filters to All if that package is hidden).

`.id(selected.first?.id)` on the detail view tells SwiftUI that a different package means a
different view. Without it SwiftUI reuses the same view and keeps its `@State`, so a list
you expanded with **Show all** would stay expanded for the next package.

### 27. Replacing a standard menu item, and a second window

The Help menu's default item opens an Apple Help Book, a special HTML bundle this app doesn't
have, so clicking it did nothing. `CommandGroup(replacing: .help) { HelpMenuButton() }` in
`BrewUpdatesApp` swaps it for our own button. Other standard groups (`.newItem`, `.toolbar`,
`.appInfo`, ...) can be replaced, or added to with `before:`/`after:`, the same way.

The button calls `openWindow(id: "help")`, which shows the `Window("Brew Updates Help", id:
"help")` scene. Like the main window it's a single `Window`, so opening it again just brings it
forward. `HelpView` is a `NavigationSplitView` over the `HelpTopic` enum: the help text is data,
and `Text(LocalizedStringKey(paragraph))` renders the Markdown in it (`**bold**`, `` `code` ``).
A plain `Text(someString)` would show the asterisks literally.

### 28. Toolbar buttons with text, and a menu of your own

The toolbar's `RunControl` used to be one `Menu` with a `primaryAction`: clicking ran Update
All and the small arrow hid Dry Run (now Check for Updates). Now it's two plain `Button`s inside a `ToolbarItemGroup`,
which lays several controls out side by side:

- `.labelStyle(.titleAndIcon)` keeps the words. In a toolbar a `Label` normally shows only
  its icon.
- `.buttonStyle(.borderedProminent)` fills Update All with the accent colour, so the button
  that changes things stands out from Check for Updates.

`CommandMenu("Run") { RunMenuItems(model: model) }` adds a whole new menu to the menu bar
(compare `CommandGroup`, which adds to or replaces part of an existing one). Menu items get
their shortcuts from `.keyboardShortcut("u")` (⌘U) and `.keyboardShortcut("u", modifiers:
[.command, .shift])` (⇧⌘U). The shortcuts are defined once, in the menu, not on the toolbar
buttons too: two controls claiming the same shortcut is ambiguous.

Commands are outside the window, so `@Environment(AppModel.self)` isn't available there.
`RunMenuItems` takes the model as a plain property instead. Because `AppModel` is
`@Observable`, reading `model.canStartRun` in `body` is still tracked, and the menu items
enable and disable themselves as runs start and finish.

### 29. A sidebar footer, and columns that follow the width

The app icon and versions in the lower-left corner (`SidebarFooter`) are attached with
`.safeAreaInset(edge: .bottom) { SidebarFooter() }` on the sidebar's `List`. A safe-area
inset reserves space along one edge and places the view there, so the list stops above it
and scrolls on its own; overlaying the footer instead would cover the last rows. The footer
is a `Button` with `.buttonStyle(.plain)` (no button chrome) that opens AppKit's standard
About panel, and `.contentShape(Rectangle())` makes the empty part of the row clickable too.

The Dashboard picks 3, 2 or 1 columns itself. `GridItem(.adaptive(minimum:))` fits as many
columns as the width allows, which left a 4 + 2 layout of the six cards on a wide window.
`.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { ... }` reports the view's
width whenever it changes, and the action stores the column count in `@State`; the grid is
then built from that many `.flexible()` columns.

### 30. Animating SF Symbols and live timers

A running run's icon spins with `.symbolEffect(.rotate, options: .repeat(.continuous),
isActive: status == .running)`, wrapped as `runningAnimation(_:)` in Components.swift.
`symbolEffect` animates an SF Symbol in place without any state of our own, and `isActive`
switches it on and off when the status changes, so finished runs stand still.

`Text(run.date, style: .timer)` shows the time since a date and updates itself every second.
SwiftUI handles the redraws, so there is no `Timer` to start or cancel. It's interpolated into
a sentence with `Text("running for \(Text(date, style: .timer))")`.

### 31. Notifications with `UserNotifications`

`NotificationService` posts notifications through `UNUserNotificationCenter`, Apple's
notification API. A notification posted by the app belongs to the app: it shows the app's
icon and is listed under "Brew Updates" in System Settings → Notifications. A command-line
tool can't do that, which is why the script's own fallback (`osascript`) shows Script Editor.

- **Permission.** `requestAuthorization(options:)` shows macOS's "Allow notifications?"
  prompt the first time and afterwards just returns the user's answer. `AppModel.start()` asks
  at launch so the prompt doesn't wait for the first 3 AM run.
- **Posting.** A `UNMutableNotificationContent` (title, body, sound) goes into a
  `UNNotificationRequest`. Its identifier is the run ID, so posting the same run twice
  replaces the notification rather than adding a second one. `trigger: nil` means "now".
- **The delegate.** Clicks come back through `UNUserNotificationCenterDelegate`. `AppDelegate`
  sets it up in `applicationWillFinishLaunching`, because clicking a notification can launch
  the app and the click is delivered right after. The click opens a `brewupdates://run/<id>`
  link, reusing the `.onOpenURL` path from 22. `willPresent` decides what happens while the
  app is frontmost (by default: nothing).
- **`nonisolated`.** The delegate methods are called off the main actor, so they are marked
  `nonisolated` and hop back with `await MainActor.run { ... }`.

What to show comes from the run's summary (`RunNotification`, tested without the UI), and
`AppModel+Notifications.swift` decides when: the newest finished run, once (the last run ID
is kept in `UserDefaults`), if it asked for a notification and finished in the last
15 minutes. When the app isn't running, the script starts it with `open -g --env
BREW_UPDATES_BACKGROUND_LAUNCH=1`; `.defaultLaunchBehavior(.suppressed)` on the `Window`
scene then keeps the main window closed, so only the menu bar icon and the notification appear. `.suppressed` also stops SwiftUI from
opening the window when the icon is clicked later, so `AppDelegate.applicationShouldHandleReopen`
opens it (see section 18).

### 32. Sheets, a shared form, and launch-argument switches

The first-run setup (`Views/Setup/SetupView.swift`) is a **sheet**: a panel that slides down
over a window and blocks it until closed. `ContentView` attaches it with
`.sheet(isPresented:)`, using a `Binding(get:set:)` over `model.setupMode`, so the model
decides when it shows (at launch when there's no LaunchAgent) and any view can open it by
setting `model.setupMode = .install` (the Dashboard's Schedule card, Settings > Schedule).

The Repeat/At rows are shared with Settings: they live in `Views/Shared/ScheduleFields.swift`
and take `@Binding var draft`, so each screen keeps its own `ScheduleDraft` and the fields
edit it directly (concept 21).

`.keyboardShortcut(.defaultAction)` makes **Set Up** answer Return and draws it as the
default (blue) button; `.cancelAction` makes **Not Now** answer Esc.

**Trying the sheet without changing your Mac:** `UserDefaults` also reads launch arguments,
so starting the app with `-ShowSetup YES` sets that key for one run. Either add it in Xcode
(Product > Scheme > Edit Scheme > Run > Arguments) or run
`open "/Applications/Brew Updates.app" --args -ShowSetup YES`. In that mode Set Up writes the
plist to `~/Library/Application Support/Brew Updates/SetupPreview/` and never calls
launchctl or touches your config.

Note: SwiftUI only renders Markdown (like `` `code` ``) in string *literals*. Joining two
literals with `+` makes a plain `String`, which shows the backticks as-is.

### 33. Two targets in one app: the launcher

`project.yml` has a second target, `BrewUpdatesLauncher` (`type: tool`), a command-line program
built from `Launcher/main.swift`. The app target lists it under `dependencies` with
`embed: true` and `destination: executables`, so Xcode builds it first and copies it into
`Brew Updates.app/Contents/MacOS/` next to the app's own executable. The app finds it with
`Bundle.main.url(forAuxiliaryExecutable:)`. It's a tiny program, with no SwiftUI or AppKit, that
replaces itself with `/bin/bash` (`execv`). It exists only so the scheduled job runs a program
signed by you, which is what lets macOS show the job under the app's name in Login Items.

The launcher is also the program macOS checks for **App Management**: when a scheduled cask
upgrade replaces an app from another developer, macOS shows "brew-updates-launcher was prevented
from modifying apps on your Mac" unless the launcher is switched on in System Settings > Privacy &
Security > App Management. An app can't request that permission, so the setup sheet has an "Allow
App Updates" section that opens the pane (`x-apple.systempreferences:...?Privacy_AppBundles`) and
reveals the launcher in Finder to drag in.

macOS records a denial only in the unified log, not in the script's logs. After a refresh, when the
newest scheduled run upgraded casks, `AppManagementCheck` runs `/usr/bin/log show` for that run's
time window with a narrow predicate (`tccd` + the permission + the launcher's name; about a second).
`AppManagementDenial` is the pure part: the query, and reading its output (skip the header, which
repeats the predicate). A hit is remembered in UserDefaults, because macOS logs only the first
denial, and the orange banner stays until Dismiss. Launch with `-ShowAppManagementNotice YES` to
see the banner without a real denial.

### 34. Minimum and ideal sizes: why a screen can push the window off

SwiftUI asks each view for three sizes: its **minimum**, its **ideal** (what it wants with no
limit) and its maximum. The window and the split views use them, and two traps showed up only on
a smaller screen (the test VM):

- **Ideal width.** `HSplitView` and `NavigationSplitView` size their columns towards the
  content's ideal width. A log line or a row of pills on one line can be 1,000+ points, so the
  column grew past the window and both sides were clipped. Fix: give the pane an explicit ideal,
  `.frame(minWidth: 480, idealWidth: 480, maxWidth: .infinity)`, so it never reports its
  content's natural width.
- **Minimum height.** `.fixedSize(horizontal: false, vertical: true)` on a `Text` means "wrap,
  never truncate". To find the minimum height SwiftUI measures the text at almost no width, where
  a paragraph is one word per line and thousands of points tall. With
  `.windowResizability(.contentMinSize)` the window must be at least that tall, so the content
  overflowed and the Security screen looked blank (the visible slice was empty table rows). Fix:
  give such text a minimum width (`GrypeInstallRow`), or a `.lineLimit` (the run header's
  package lists).

To see sizes while debugging, log them with `onGeometryChange(for: CGSize.self)` and read them
with `/usr/bin/log show`. Note that `.layoutPriority` and `.navigationSplitViewColumnWidth`
only work as the outermost modifier, so a debugging modifier placed after them changes the
layout.

### 35. Running from the right place, and what the hardened runtime blocks

`BrewUpdatesApp` decides at launch which view the window shows: `AppLocation.current` checks
`Bundle.main.bundleURL`, and when the app runs from its disk image (a read-only volume),
Downloads or a "translocated" copy (macOS runs a downloaded app from a random read-only folder
until it's moved), the window holds `MoveToApplicationsView` instead of `ContentView`, and
`MenuBarExtra(isInserted:)` hides the menu bar icon. The choice is made once, when the scene is
built, which is fine because moving relaunches the app.

The hardened runtime (needed for notarization) blocks some things silently. One showed up here:
`NSRunningApplication.terminate()` asks another app to quit with an Apple event, which needs an
entitlement this app doesn't have, so it did nothing. `forceTerminate()` sends a signal instead.
Test anything that launches processes or talks to other apps with a Release build
(`install-app.sh` signs with the hardened runtime), not only from Xcode.

### 36. Swift packages, and an Objective-C library in a SwiftUI app

Sparkle comes in as a Swift package: `packages:` in `project.yml` names its repository and an
exact version, and `- package: Sparkle` adds it to the app target. Xcode downloads it into
DerivedData (`SourcePackages`); the version is pinned so a build never changes underneath you.

Sparkle is written in Objective-C, which shows in `State/AppUpdater.swift`:

- Its delegate must be an `NSObject`. Sparkle's headers mark its classes and protocols
  `NS_SWIFT_UI_ACTOR`, which Swift imports as `@MainActor`, so the delegate class is
  `@MainActor` too.
- It announces changes with key-value observing (`observe(\.canCheckForUpdates)`), not
  `@Observable`. `AppUpdater` turns those into an `@Observable` property so menus update.
- Settings stored by Sparkle itself (automatic checks) are exposed as computed properties
  that call `access(keyPath:)` / `withMutation(keyPath:)`, the two calls `@Observable` makes
  for stored properties, so SwiftUI still notices changes. `@Bindable` in
  `AboutSettingsView` turns them into toggles.

`#if !DEBUG` in `AppDelegate` is compile-time: Xcode's Debug configuration defines `DEBUG`, so
copies run from Xcode never start the updater.

### 37. An app that removes itself: a pure plan, then a button

After Settings > Uninstall, the app can offer to move its own bundle to the Trash. Deleting the
app you are running is safe on macOS (its code is already loaded), but deciding *whether* to is
the risky part, so that decision is a plain enum, `AppTrashPlan` (in `Models/`, so it has tests):
`.trash(url)` only for a `.app` directly in /Applications or ~/Applications, `.homebrewCask`
when the Caskroom has a folder for it, otherwise `.unavailable` (Debug builds, the disk image).
The view does a `switch` over the plan to choose its text and buttons, and the Trash move itself
reuses `AppUninstaller`'s injectable `discard`, so tests delete a temp folder instead of filling
your real Trash.

### 38. Why the schedule wakes the script every half hour

launchd can only say "at 8:00" in the Mac's own time zone, and it remembers the zone it saw at
login, so after a flight an "8 AM" job fired at 5 AM and reloading it didn't help. The fix moves the
decision into the script: the LaunchAgent starts it at :00 and :30 with `--scheduled-gate
daily@08:00`, and the script asks `date` (with `TZ` set to `SCHEDULE_TIMEZONE`) whether 8:00 has
come where you live and whether it already ran today. In Swift, `ScheduleDraft` writes the gate and
`Schedule.parse` reads it back, so the rest of the app still sees "Daily at 08:00".
`TimeZoneChange` is a small value type with a pure `detect` function, which is why the question
"should we ask?" is tested without any UI.

## Trying the actions safely

- **Check for Updates** (toolbar, ⇧⌘U, or the menu bar) runs `brew update` to fetch the latest
  package versions, then upgrades nothing and shows the live output.
  Try **Stop** partway through. The run appears in the list as *Cancelled*.
- **Exclude from Updates** edits `~/.brew_update_config`; **Include** puts it back. Open the
  file to watch the `EXCLUDED_FORMULAE=` line change while your comments stay.
- **Pin**/**Unpin** run `brew pin`/`brew unpin`; check with `brew list --pinned`.
- **Update All…** and **Upgrade…** always ask first, and run exactly what the 3 AM job runs.
- **Settings → Schedule**: change the time and press **Save**. A green "Saved · next run …"
  appears next to the buttons for 5 seconds (`SaveBar`, cleared by `.task(id:)`). Check with
  `launchctl print gui/$(id -u)/com.jxman.brew-updates | grep -A4 "event triggers"` or the
  dashboard's Schedule card. The previous plist is kept as
  `~/Library/LaunchAgents/com.jxman.brew-updates.plist.app-backup`. Comments in the plist are
  not preserved when the app rewrites it.
- **Settings → Updates** edits `~/.brew_update_config`; only the settings you change are
  rewritten.
- **Backups** only reads files until you press **Reinstall Missing…**, which asks first and
  runs `brew bundle install --no-upgrade` for just the missing taps, formulae and casks.
- **Dependencies** (inspector, formulae only): what a package needs, what needs it, and for a
  dependency which of your packages it was installed for. Click a name to jump to it. Read-only.
- **Uninstall…** (right-click a package, the inspector, or the Delete key) always asks first.
  The dialog warns if another installed formula still needs the package; brew refuses to
  remove those anyway. Try it on something small you can reinstall, like `brew install cowsay`.
- **Links**: with the app running, try `open "brewupdates://installed"` in Terminal.
- **Security → Scan Now** (⇧⌘S) runs grype and `brew vulns` read-only, at the same time (about
  20 seconds, grype being the slow one), and shows the result as the newest scan. Findings for packages you've uninstalled since a scan are hidden.
- **Doctor** only reads logs. **Check Now** (⇧⌘D) runs `brew doctor`, which changes nothing.
  Suggested fixes are only copied to the clipboard; you run them yourself in Terminal.

## Things to try

Small, safe changes for practice. Use previews (⌥⌘↩) to see the result immediately.

1. **Change the card layout.** In `DashboardView`, change `GridItem(.adaptive(minimum: 260))`
   to `200` or `400` and watch the columns reflow.
2. **Add a row to the System card.** Add another `GridRow` showing `model.runs.count` as
   "Runs on disk".
3. **Add a filter.** Add `case pinned = "Pinned"` to `InstalledView.Filter` (the Status
   picker) and handle it in `matchesFilter` (`package.isPinned`). The segmented control picks
   it up automatically, and it combines with the Kind picker (All / Formulae / Casks).
4. **Change colours.** Edit `RunStatus.color` in `Components.swift`, for example make
   `.partial` yellow.
5. **Write a test.** Add a case to `ScheduleTests` for a monthly schedule
   (`<key>Day</key><integer>1</integer>`) and run ⌘U.
6. **Add a run option.** Add `case updateFormulaeOnly` to `ScriptAction` that passes
   `--skip-casks`, fill in the `switch` statements the compiler flags, and add it to the
   toolbar menu in `ContentView.RunControl`.
7. **Teach Doctor a new warning.** Find a headline in
   `/opt/homebrew/Library/Homebrew/diagnostic.rb`, add a `DoctorCheck` case with a fragment of
   it, give it a summary in `DoctorAdvice.summaries`, and add the headline to
   `DoctorReportTests.recognisesChecks`.
8. **Colour the live output.** In `LogLineRow` (`LogView.swift`), give `.output` lines that
   start with `==>` (brew's headings) a bold font.

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| New file doesn't appear in Xcode / "cannot find X in scope" | `cd app && xcodegen generate` |
| macOS asks whether `xctest` or Xcode may access Documents | The repo is in `~/Documents`. Allow it for Xcode. Command-line builds use the default DerivedData in `~/Library` to avoid this |
| Orange banner about the script or schedule | The app installs its bundled script and moves an old `com.user.brew-update` LaunchAgent over at launch (`AppModel+Installation.swift`). The banner shows why that failed; quit and reopen the app to retry. Logs: `log show --predicate 'subsystem == "com.jxman.BrewUpdates"' --last 10m` |
| Issue navigator shows "Update to recommended settings" | Usually after an Xcode upgrade. **Don't click Perform Changes** (the next `xcodegen generate` undoes it). Note the pre-checked settings, add them to `settings.base` in `project.yml`, set `options.xcodeVersion` to the new Xcode version, and regenerate |
| Schedule Save says an update is running | Reloading the LaunchAgent would stop a scheduled run in progress. Wait for it to finish (Runs shows it as Running) |
| Schedule toggle won't turn on | Check `launchctl print gui/$(id -u)/com.jxman.brew-updates`. If the plist is missing, run `scripts/setup.sh` |
| Notifications come from Script Editor, not the app | Launch the app once so it records its location in `~/.brew_logs/.brew-updates-app`, and make sure the installed script is v2.5.0+ (reinstall the app) |
| No notification from the app | Allow notifications for Brew Updates in System Settings → Notifications (if you once denied it: `tccutil reset UserNotification com.jxman.BrewUpdates`), and check that `ENABLE_NOTIFICATIONS=true` |
| A backup shows many `vscode` entries as added/missing | Backups made by app runs before phase 4 lacked VS Code extensions (the app's PATH didn't include `/usr/local/bin`). They age out after `MAX_BACKUP_COUNT` runs |
| A cask shows "App missing" | The app was deleted (or renamed) outside Homebrew, but brew still lists it. Doctor lists these with **Clear Record…** buttons, or `brew reinstall --cask <name>` gets the app back |
| A cask you installed isn't in the Installed list | Homebrew can't read its definition (often a tap that a Homebrew update broke), so it skips it. Doctor lists it with Homebrew's error and a link to report it to the tap |
| A self-updating cask looks out of date | Homebrew doesn't upgrade `auto_updates` casks, so its record is old. The Installed column shows the app's own version; "Update pending" means the app hasn't updated itself yet — open it |
| A password dialog from "Brew Updates" appears during an uninstall or restore | Expected: brew needs administrator rights to remove or install system files (installer receipts, background helpers). It comes from the app's `brew-askpass.sh`; Cancel stops that step |
| Update All / Check for Updates greyed out | A run is already in progress (scheduled or from Terminal), or the deployed script is older than the app needs (see the orange banner) |
| Run ends at once with "Another update is already running" | Exit code 5: another run holds `~/.brew_logs/.brew-updates.lock`. Wait for it, or check the Runs list |
| Preview shows an error or stops updating | ⌥⌘P to refresh; ⌘⇧K then ⌘B if it persists |
| Dock or Finder still shows the old (or generic) app icon | macOS caches icons. Quit the app, run `touch "$(ls -d ~/Library/Developer/Xcode/DerivedData/BrewUpdates-*/Build/Products/Debug/Brew\ Updates.app)"` and relaunch; if it persists, `killall Dock` |
| Build fails after pulling changes | `xcodegen generate`, then ⌘⇧K and build again |
| "Untrusted developer" / signing prompts | The app is ad-hoc signed for local use (`CODE_SIGN_IDENTITY: "-"` in `project.yml`); building it yourself avoids Gatekeeper prompts |
