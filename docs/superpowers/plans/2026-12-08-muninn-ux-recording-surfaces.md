# Muninn UX pass, increment 2: Recording surfaces — implementation plan

> **For agentic workers:** run with the `plan-run` skill (subagent-driven). Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Status:** In progress — PR #12 (predicted)
**Goal:** The Record shortcut, the Recording and Permissions panes, the menu bar menu, the call
prompt and the recording pill, as the spec describes them.
**Architecture:** The rules live in MuninnCore and are unit tested: what the Record shortcut does in
each recording state, which shortcut a combination conflicts with, where the call prompt and the
pill go, and how a menu line is cut to one line. The app wires them: `RecordingController`
registers both shortcuts, the panes and the menu read the settings, and the panels place
themselves from the MuninnCore rules.
**Tech stack:** Swift 5 language mode, SwiftUI with AppKit where needed, Swift Testing, macOS 26.
**Spec:** `docs/superpowers/specs/2026-11-03-muninn-ux-pass-design.md`, sections "Settings"
(Recording, Permissions, failed saves), "Menu bar menu", "Call prompt", "Recording pill",
"Amendment for pull request 3" (items 4, 6 and 7), "Increments (pull request 3)" item 2, and
acceptance 7, 8 and 9 (the Record shortcut and the call prompt's Return).
**Stacks on:** increment 1, `feat/ux-pass-part-3` (PR #11). Its plan,
`2026-12-08-muninn-ux-settings-window.md`, holds the Settings shell and decision 2 (failed saves),
which this plan reuses.

## Global constraints

- `MuninnCore` stays dependency-free. Swift 5 language mode. In the app target the settings type is
  `MuninnCore.Settings`.
- Copy: sentence case for every label, button and menu item; real ellipses (…) only where more input
  follows; "This Mac", "Network Mac", "Claude"; British spelling; "recap", never "summary".
- Colours, fonts, spacing and radii come from `Muninn/Design/Theme.swift` (`Theme`, `Space`,
  `Radius`); no hard-coded colours. `Theme.recording` is for the recording dot, the menu bar icon
  and the stop button only.
- Text in a role colour (success, attention, problem) sits on `Theme.contentBackground`, the
  background `PaletteTests` checks those colours against.
- Every icon-only control has an accessibility label; level meters expose their value; every status
  sign has text; no emoji as interface; no fixed widths that truncate labels or names.
- The call prompt never takes keyboard focus (`FloatingPanel.canBecomeKey` stays `false`).
- Build and test commands run outside the agent sandbox (AGENTS.md), with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`:
  - core: `swift test --package-path Packages/MuninnCore`
  - platform: `swift test --package-path Packages/MuninnPlatform`
  - app: `mise exec -- xcodegen generate`, then
    `xcodebuild -project Muninn.xcodeproj -scheme Muninn -configuration Debug -derivedDataPath build/dd.noindex -quiet build`
- Implementers run the suites for what they changed, never the full suite; the controller runs
  everything after the last task. Implementers can't launch the app: every check by hand goes to
  the PR's "Check by hand" list for the owner (end of this plan).

## Decisions this plan takes (rulings inside the spec)

1. **The Record shortcut is a function of the recording state** (amendment 4), in MuninnCore:
   offering → record that call; idle → start a conversation; the all-audio question or any
   `.recording` state → nothing. Starting and finishing are `.recording` states in
   `RecordingFlowState`, so the state alone decides.
2. **Each shortcut has its own problem**, named in its title ("The Record shortcut ⌃⌥⌘R is used by
   another app", "The flag shortcut ⌃⌥⌘F …"), kept per shortcut on `AppModel.shortcutProblems` and
   shown under that shortcut's recorder. A settings file edited by hand to give both the same keys
   keeps them for Record; the flag shortcut then shows "can't be used".
3. **Muninn's own shortcuts are off while a recorder listens.** A Carbon hot key reaches Muninn
   before any key event, so pressing ⌃⌥⌘R in the recorder would otherwise start a conversation.
   Listening ends on Escape, on a click on the recorder, on an accepted shortcut, when the pane
   disappears, and when Muninn stops being the active app.
4. **The recorder, the app picker and the model pickers save as controls** (`updateSettings`):
   a failed save shows the stored value again and the window's card offers Try again, as
   increment 1's decision 2 (revised) does for every control. No text field is left in the pane.
5. **The menu's status block shows every line that applies**, in this order: recording, current
   work, needs attention, sign-in needed, recording notices. The spec lists them as alternatives;
   showing only one would hide information (anti-goal). Each notice is one menu item cut to one
   line (48 characters) that opens the problem in Activity, so nothing widens the menu.
6. **Where the call prompt goes** (amendment 6): the icon counts as on screen when its centre is on
   a screen and, on a screen with a notch, inside one of the areas beside the notch. The prompt is
   centred under the icon, its top 8 pt below the menu bar, kept 8 pt inside that screen's visible
   frame. Otherwise today's place: 16 pt from the top-right corner of the pointer's screen.
7. **The pill's position** is saved to `pill.json` in Muninn's state folder, beside
   `playback.json`, after the owner drags it. It is restored only when the pill fits wholly on a
   connected screen; otherwise it goes where it goes today, top centre of the pointer's screen.
8. **Model names** come from a new `SpeechModelID.pickerName`; `displayName` stays as it is for the
   live transcript window and the download messages.
9. **`HotkeyText` goes** (typed shortcut text, its parse and format, and `SettingsValidation.hotkey`)
   with the text field it served; problems and the interface show keys as symbols.
10. **Permissions are cards** like Accounts, so the status text in a role colour sits on the
    content background. The Permissions pane's ideal height becomes 640.
11. **Menu copy:** "Open Meetings" (a window, so no ellipsis); "Show live transcript" only while
    recording; "Sign in again to <account>…" replaces the "⚠ … (calendar)" item and opens the
    Accounts pane.

## Review focus

1. A Record shortcut press in every recording state: never ends a recording or starts a second
   one, records an offered call, and never records a declined one (Task 1 tests; by hand, check 3).
2. Pressing the current Record shortcut while a recorder listens starts nothing (decision 3; by
   hand, check 2).
3. A menu bar icon behind the notch or pushed off by a menu bar manager: the prompt falls back to
   the top-right corner and never lands off screen (Task 2 tests).
4. A pill position saved on a display that is no longer connected: the pill shows at the default
   place (Task 2 test).
5. A shortcut save that fails: the recorder shows the stored keys and the window card's Try again
   saves the new ones (decision 4; by hand, check 10).

---

### Task 1: The Record shortcut's rules in MuninnCore

**Depends on:** none.

**Files:**
- Create: `Packages/MuninnCore/Sources/MuninnCore/Pipeline/RecordingShortcut.swift`
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Storage/Settings.swift` (`recordHotkey`,
  `Hotkey.symbols`, `Hotkey.hasSameKeys(as:)`)
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Problems/Problems.swift:126-132`
- Create: `Packages/MuninnCore/Tests/MuninnCoreTests/RecordingShortcutTests.swift`
- Modify: `Packages/MuninnCore/Tests/MuninnCoreTests/StorageTests.swift` (near lines 731 and 863),
  `ProblemTests.swift:38-39,206-207`, `ProblemTranslatorTests.swift:291,297` (new signatures)
- Modify: `Muninn/RecordingController.swift:652-663` (call sites only, so the app still builds)

**Interfaces:**
- Produces:
  - `Settings.recordHotkey: Hotkey`, default `Hotkey(key: "R", modifiers: ["control", "option", "command"])`,
    decoded with `merged(... default: d.recordHotkey)` like `flagHotkey`; the memberwise init gets
    the parameter `recordHotkey: Hotkey = Hotkey(key: "R", modifiers: ["control", "option", "command"])`
    after `flagHotkey`, so existing callers compile.
  - `Hotkey.symbols: String`: modifiers in the order ⌃ ⌥ ⇧ ⌘ whatever their stored order, then the
    key as stored.
  - `Hotkey.hasSameKeys(as: Hotkey) -> Bool`: keys equal ignoring case, modifier sets equal
    ignoring case and order.
  - `public enum RecordingShortcut: CaseIterable, Sendable { case record, flag }` with
    `var title: String` ("Record", "Flag this moment"), `var noun: String` ("Record shortcut",
    "flag shortcut"),
    `var keyPath: WritableKeyPath<Settings, Hotkey>` (`\.recordHotkey`, `\.flagHotkey`) and
    `func conflict(for hotkey: Hotkey, in settings: Settings) -> RecordingShortcut?` (the other
    shortcut when its keys are the same; never itself).
  - `public enum RecordShortcutAction: Equatable, Sendable { case recordCall, startConversation, nothing }`
    and `RecordingFlow.recordShortcut(in state: RecordingFlowState) -> RecordShortcutAction`.
  - `Problems.hotkeyInUse(_ shortcut: RecordingShortcut, keys: String, details:)` and
    `Problems.hotkeyUnsupported(_ shortcut: RecordingShortcut, keys: String, details:)`; titles
    `"The \(shortcut.noun) \(keys) is used by another app"` and
    `"The \(shortcut.noun) \(keys) can't be used"`; explanations and actions unchanged.

- [ ] **Step 1: Write the failing tests** in `RecordingShortcutTests.swift` and `StorageTests.swift`:
  - `recordShortcut(in:)`: `.idle` → `.startConversation`; `.offering(call)` → `.recordCall`;
    `.confirmAllAudio(call)` → `.nothing`; `.recording(.micOnly, call: nil)`,
    `.recording(.process(bundleID:pid:), call: call)` and `.recording(.allSystemAudio, call: call)`
    → `.nothing` (one test per state, acceptance 9).
  - `hasSameKeys`: `R` + `["control","option","command"]` vs `r` + `["command","Control","option"]`
    → true; `G` vs `R` → false; `["control","command"]` vs `["control","option","command"]` → false.
  - `symbols`: `R` + `["command","control","option"]` → `"⌃⌥⌘R"`; `F5` + `["shift","command"]` →
    `"⇧⌘F5"`.
  - `conflict`: with the defaults, `RecordingShortcut.record.conflict(for: <⌃⌥⌘F>, in: .defaults)`
    → `.flag`; `for: <⌃⌥⌘G>` → nil; `RecordingShortcut.flag.conflict(for: <⌃⌥⌘F>, in: .defaults)`
    → nil (its own keys).
  - Problems: `hotkeyInUse(.record, keys: "⌃⌥⌘R").title != hotkeyInUse(.flag, keys: "⌃⌥⌘R").title`
    (the notice dedupes by title, so both must be able to show).
  - Storage: `Settings.defaults.recordHotkey == Hotkey(key: "R", modifiers: ["control","option","command"])`;
    a file without `recordHotkey` loads the default; `"recordHotkey":{"key":"G"}` loads `G` with
    `["control","option","command"]`; `"recordHotkey":"R"` loads the default.
- [ ] **Step 2: Run them to see them fail.** `swift test --package-path Packages/MuninnCore --filter "RecordingShortcutTests|StorageTests"` → fails to compile.
- [ ] **Step 3: Implement** the Interfaces above; update the existing problem tests and the two
  `RecordingController` call sites (`.flag`, keys still from `HotkeyText.format` until Task 3).
- [ ] **Step 4: Run the suites.** `swift test --package-path Packages/MuninnCore` → all pass; build
  the app → succeeds.
- [ ] **Step 5: Commit.** `Decide what the Record shortcut does in each recording state`

### Task 2: Panel placement and the pill's remembered position in MuninnCore

**Depends on:** none.

**Files:**
- Create: `Packages/MuninnCore/Sources/MuninnCore/Presentation/PanelPlacement.swift`
- Create: `Packages/MuninnCore/Sources/MuninnCore/Storage/RememberedPosition.swift`
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Storage/MuninnPaths.swift` (`pillFile`)
- Create: `Packages/MuninnCore/Tests/MuninnCoreTests/PanelPlacementTests.swift`

**Interfaces:**
- Produces:
  - `public struct ScreenArea: Equatable, Sendable { var frame: CGRect; var visibleFrame: CGRect; var besideNotch: [CGRect] }`
    (`besideNotch` empty on a screen without a notch), with a public memberwise init.
  - `public enum PanelPlacement` with `static let margin: CGFloat = 8`, and
    - `static func belowIcon(_ icon: CGRect, size: CGSize, screens: [ScreenArea]) -> CGPoint?`:
      the panel's top-left (AppKit coordinates, y up) per decision 6, nil when the icon is not on
      screen;
    - `static func topRight(size: CGSize, in visible: CGRect) -> CGPoint`:
      `(visible.maxX - size.width - 16, visible.maxY - 16)`;
    - `static func topCentre(size: CGSize, in visible: CGRect) -> CGPoint`:
      `(visible.midX - size.width / 2, visible.maxY - 16)`;
    - `static func restored(_ saved: CGPoint?, size: CGSize, screens: [ScreenArea]) -> CGPoint?`:
      `saved` when the rectangle `(saved.x, saved.y - size.height, size)` lies wholly inside some
      screen's `frame`, else nil.
  - `public final class RememberedPosition: @unchecked Sendable` with `init(file: URL)`,
    `func load() -> CGPoint?` (nil when the file is missing or doesn't parse) and
    `func save(_ point: CGPoint)` (atomic, `StorageJSON.encoder()`, logs a failure as
    `PlaybackPositions` does).
  - `MuninnPaths.pillFile`: `state/pill.json`.

- [ ] **Step 1: Write the failing tests.** Screens: plain `frame (0,0,1440,900)`, `visible (0,0,1440,875)`;
  notched `frame (0,0,1512,982)`, `visible (0,0,1512,950)`, `besideNotch [(0,950,660,32), (852,950,660,32)]`;
  second `frame (1440,0,1920,1080)`, `visible (1440,0,1920,1055)`. Panel size `(340,120)`.
  - icon `(1200,875,24,25)` on the plain screen → `(1042, 867)`;
  - icon `(1420,875,20,25)` → x clamped to `1092`;
  - icon `(-500,875,24,25)` → nil;
  - notched screen, icon `(700,950,24,32)` (behind the notch) → nil; icon `(1200,950,24,32)` →
    `(1042, 942)`;
  - icon `(2900,1055,24,25)` with both plain and second screens → placed inside the second
    screen's visible frame, top `1047`;
  - `restored`: `(100,800)` with the plain screen → `(100,800)`; `(2000,800)` with only the plain
    screen → nil; `nil` → nil;
  - `RememberedPosition`: save `(120.5, 640)` and a new instance on the same file loads it; a
    missing file and a file holding `not json` load nil.
- [ ] **Step 2: Run them to see them fail.** `swift test --package-path Packages/MuninnCore --filter PanelPlacementTests` → fails to compile.
- [ ] **Step 3: Implement** the Interfaces above. An icon is on screen when a screen's `frame`
  contains its centre and, where `besideNotch` is not empty, one of those areas contains it too.
- [ ] **Step 4: Run the suite.** `swift test --package-path Packages/MuninnCore` → all pass.
- [ ] **Step 5: Commit.** `Place the call prompt under the menu bar icon and remember the pill's place`

### Task 3: Register the Record shortcut beside the flag shortcut

**Depends on:** Task 1.

**Files:**
- Modify: `Muninn/RecordingController.swift` (`apply(settings:)`, `registerHotkey`, a new
  `recordShortcutPressed()`)
- Modify: `Muninn/AppModel.swift` (`hotkeyError` → `shortcutProblems`, `listeningShortcut`)
- Modify: `Muninn/Views/SettingsView.swift:195-202` (read `shortcutProblems[.flag]` until Task 4)
- Modify: `Packages/MuninnPlatform/Sources/MuninnSystem/GlobalHotkey.swift` (add
  `HotkeyParser.key(forKeyCode:)`)
- Modify: `Packages/MuninnPlatform/Tests/MuninnSystemTests/SystemTests.swift`

**Interfaces:**
- Consumes: `RecordingShortcut`, `RecordingFlow.recordShortcut(in:)`, `Hotkey.symbols`,
  `Hotkey.hasSameKeys(as:)`, the new `Problems.hotkey…` signatures.
- Produces:
  - `AppModel.shortcutProblems: [RecordingShortcut: Problem]` (`@Published`), replacing
    `hotkeyError`.
  - `AppModel.listeningShortcut: RecordingShortcut?` (`@Published`): the recorder that is listening.
  - `RecordingController.recordShortcutPressed()` and `var recordHotkey: Hotkey`
    (`model.settings.recordHotkey`, for the call prompt's hint).
  - `HotkeyParser.key(forKeyCode: Int) -> String?`: the inverse of its key table.

- [ ] **Step 1: Write the failing tests** in `SystemTests.swift`: `key(forKeyCode: kVK_ANSI_R) == "R"`,
  `key(forKeyCode: kVK_ANSI_7) == "7"`, `key(forKeyCode: kVK_F5) == "F5"`,
  `key(forKeyCode: kVK_Return) == nil`; and for each of those three keys,
  `HotkeyParser.carbon(Hotkey(key: key, modifiers: ["command"]))?.keyCode == UInt32(code)`.
- [ ] **Step 2: Run them to see them fail.** `swift test --package-path Packages/MuninnPlatform --filter SystemTests` → fails to compile.
- [ ] **Step 3: Implement.**
  - `RecordingController` keeps `[RecordingShortcut: GlobalHotkey]` and the hot keys it registered
    them for. `apply(settings:)` re-registers both when either shortcut changes; it subscribes to
    `model.$listeningShortcut` and unregisters both while it is non-nil, registering them again when
    it returns to nil (decision 3).
  - Registering: Record first, then flag. The flag shortcut with the same keys as Record is not
    registered and gets `hotkeyUnsupported(.flag, …)` (decision 2). Other failures keep today's
    mapping (`.unsupported` → `hotkeyUnsupported`, a status → `hotkeyInUse` with the `OSStatus`
    details), with `keys: hotkey.symbols`. A shortcut's problem is set in
    `model.shortcutProblems[shortcut]` (nil on success) and posted only when it differs from the one
    already held, so suspending and resuming doesn't post it again.
  - The Record handler calls `recordShortcutPressed()`, which switches on
    `RecordingFlow.recordShortcut(in: state)`: `.recordCall` → `record()`, `.startConversation` →
    `startConversation()`, `.nothing` → nothing. The flag handler calls `flag()` as today.
- [ ] **Step 4: Run the suites and build.** `swift test --package-path Packages/MuninnPlatform --filter SystemTests` → pass; build the app → succeeds.
- [ ] **Step 5: Commit.** `Register the Record shortcut and give each shortcut its own problem`

### Task 4: Recording pane: app picker, shortcut recorder and model names

**Depends on:** Tasks 1 and 3.

**Files:**
- Create: `Muninn/Views/RecordingPane.swift` (`RecordingPane`; `LiveModelPicker` and `ModelPicker`
  move here)
- Create: `Muninn/Views/ShortcutRecorder.swift`
- Create: `Muninn/Views/WatchListPicker.swift`
- Modify: `Muninn/Views/SettingsView.swift` (remove `RecordingTab` and the pickers; show
  `RecordingPane()`)
- Modify: `Muninn/Views/SettingsFields.swift` (remove `SettingsValidation.hotkey`)
- Modify: `Packages/MuninnPlatform/Sources/MuninnSystem/GlobalHotkey.swift` (remove `HotkeyText`)
  and `SystemTests.swift:25-42` (its tests go with it)
- Modify: `Packages/MuninnPlatform/Sources/MuninnSpeech/SpeechModels.swift` (`pickerName`)

**Interfaces:**
- Consumes: `RecordingShortcut` (`noun`, `keyPath`, `conflict`), `Hotkey.symbols`,
  `HotkeyParser.carbon`, `HotkeyParser.key(forKeyCode:)`, `AppModel.listeningShortcut`,
  `AppModel.shortcutProblems`, `updateSettings`, `editedSettings`.
- Produces: `SpeechModelID.pickerName`: "Parakeet v3 — fast", "Parakeet Ultra", "Whisper large v3
  turbo — most accurate" (amendment 7).

- [ ] **Step 1: Implement `ShortcutRecorder(shortcut: RecordingShortcut)`.** A bordered button
  showing the stored keys as symbols; while `model.listeningShortcut == shortcut` it reads
  "Type a shortcut…" with "Esc cancels" in secondary text beside it. A click sets
  `listeningShortcut` to this shortcut, or to nil when it is already listening. While listening, a
  local `keyDown` monitor consumes every key: Escape ends listening; otherwise it builds a `Hotkey`
  from the key code (`HotkeyParser.key(forKeyCode:)`) and the control, option, shift and command
  flags (in that order) and refuses, keeping on listening, with an attention notice under the
  recorder:
  - an unknown key: "Use a letter, a digit or F1 to F12";
  - no control, option or command (`HotkeyParser.carbon` is nil): "Add control, option or command";
  - a conflict: "\(symbols) is already the \(other.noun)".

  An accepted shortcut saves with `model.updateSettings { $0[keyPath: shortcut.keyPath] = hotkey }`
  and ends listening (decision 4). Listening also ends on disappear and on
  `NSApplication.didResignActiveNotification`. Accessibility label "\(shortcut.title) shortcut,
  \(symbols)", hint "Click, then type a new shortcut".
- [ ] **Step 2: Implement `WatchListPicker`.** One row per entry of `model.editedSettings.watchList`
  (identified by index): the app's icon (20 pt, from `NSWorkspace.urlForApplication(withBundleIdentifier:)`)
  and name (`AppNames.name(bundleID:)`); an app that isn't installed shows its bundle identifier
  and "Not installed" in secondary text, with no icon. Each row has a remove button
  (`minus.circle`, accessibility label "Remove \(name)") saving
  `model.updateSettings { $0.watchList.removeAll { $0 == entry } }`. Under the rows, "Add app…"
  opens an `NSOpenPanel` on `/Applications` (`allowedContentTypes [.application]`, several at
  once, prompt "Add") and saves, inside the change, every chosen bundle identifier the list
  doesn't already hold, compared lowercased. When nothing was added it says so in one line under
  the button: "Already in the list" or "Muninn can't watch that app" (no bundle identifier).
- [ ] **Step 3: Implement `RecordingPane`**, a grouped `Form`:
  - "Call apps": `WatchListPicker`, then the help "Muninn offers to record when one of these apps
    starts using the microphone."
  - "Shortcuts": a row per `RecordingShortcut` titled `shortcut.title`, each with its `ShortcutRecorder` and, under
    it, `model.shortcutProblems[shortcut]` as a compact `ProblemCard` with Show in Activity; the
    help "Records the call Muninn offers, or starts a conversation when none is offered."
  - "Recording": "Show the recording pill" and the echo cancellation toggle with today's help.
  - "Speech models": "Live model" (the models that can stream) and "Final model" (all, plus a
    stored value Muninn doesn't know, shown raw), each item labelled
    `SpeechModelID(rawValue:)?.pickerName ?? rawValue`.
- [ ] **Step 4: Build** the app (Global constraints) and run
  `swift test --package-path Packages/MuninnPlatform --filter SystemTests` → both succeed.
- [ ] **Step 5: Commit.** `Pick watched apps from a list and record shortcuts by typing them`

### Task 5: Permissions pane

**Depends on:** none.

**Files:**
- Create: `Muninn/Views/PermissionsPane.swift`
- Modify: `Muninn/Views/SettingsView.swift` (remove `PermissionsTab`; show `PermissionsPane()`)
- Modify: `Muninn/AppModel.swift` (`SettingsTab.idealHeight`: Permissions 640, decision 10)

- [ ] **Step 1: Implement** a scroll view of four `settingsCard()`s, each with the permission's name
  (`Theme.interface`, semibold), its state line, one sentence, and a button to its System Settings
  pane. States refresh on appear and on `NSApplication.didBecomeActiveNotification`, as today.
  - Microphone: from `AVCaptureDevice.authorizationStatus(for: .audio)`: "Allowed" (success),
    "Denied" or "Restricted" (problem), "Not asked yet" (secondary). "macOS asks the first time a
    recording starts. Without it, Muninn can't record." Button "Open Microphone settings"
    (`…security?Privacy_Microphone`).
  - Notifications: from `UNUserNotificationCenter.current().notificationSettings()` (only inside an
    app bundle, else "Not reported by macOS"): authorised, provisional or ephemeral → "Allowed"
    (success), denied → "Off" (attention), not determined → "Not asked yet". "macOS asks the first
    time Muninn has a recap ready or a meeting needs you." Button "Open Notifications settings"
    (`x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=` +
    `AppIdentity.bundleIdentifier`).
  - System Audio Recording: "Not reported by macOS" (secondary). "macOS asks the first time
    Muninn records a call. If it's denied, the call's side of the recording is silent, and after a
    minute the pill warns that it hears no call audio." Button "Open System Audio Recording
    settings" (`…security?Privacy_AudioCapture`).
  - Local Network: "Not reported by macOS". "macOS asks the first time Muninn contacts the Network
    Mac. If it's denied, the Network Mac's card says it can't be reached." Button "Open Local
    Network settings" (`…security?Privacy_LocalNetwork`).
- [ ] **Step 2: Build** the app → succeeds.
- [ ] **Step 3: Commit.** `Show all four permissions with their state and where to change them`

### Task 6: Menu bar menu

**Depends on:** Task 1.

**Files:**
- Create: `Packages/MuninnCore/Sources/MuninnCore/Presentation/MenuText.swift`
- Create: `Packages/MuninnCore/Tests/MuninnCoreTests/MenuTextTests.swift`
- Modify: `Muninn/Views/MenuBarContent.swift`

**Interfaces:**
- Consumes: `Settings.recordHotkey`, `SidebarSign`, `MeetingLabels.sidebarTime`,
  `MeetingGrouping.group`, `ProcessingDisplay.workLine` and `.attentionLine`.
- Produces: `MenuText.oneLine(_ text: String, limit: Int = 48) -> String`.

- [ ] **Step 1: Write the failing tests** for `oneLine`: a 20-character text comes back unchanged;
  a 60-character sentence comes back at most 48 characters long, cut after the last whole word
  that fits, with trailing spaces and `,.;:·` removed, ending in "…"; a single 60-character word
  comes back as its first 47 characters and "…".
- [ ] **Step 2: Run them to see them fail.** `swift test --package-path Packages/MuninnCore --filter MenuTextTests` → fails to compile.
- [ ] **Step 3: Implement `oneLine`**, then the menu, top to bottom (decisions 5 and 11):
  - Status block, each line when it applies, then a divider when any did: while recording, a line
    of its own view observing `recorder.metrics` ("Starting…", "Finishing…", or "Recording ·
    12:04" / "Paused · 12:04" with `RecordingPillView.format`); the work line; the attention line
    (a button that opens the Needs attention list, as today); "Sign in again to \(account)…" per
    account that needs it (`model.showSettings(.accounts)`); each notice as a button titled
    `MenuText.oneLine(problem.title)` that calls `model.showInActivity(problem)`, then "Dismiss".
  - Record items by state (amendment 4): idle, "Record call in <app>" per active call, then "Record
    a conversation…" with the Record shortcut; offering, "Record call in <app>" with the Record
    shortcut, then "Not this one"; the all-audio question, "Record all audio (can't isolate
    <app>)" and "Cancel"; recording, "Flag this moment", "Pause" or "Resume", "Stop recording" (no
    longer the "Recording"/"Paused" text, which moved to the status block).
  - "Show live transcript", only while recording.
  - "Recent" and the five newest meetings, each titled `"\(MenuText.oneLine(title, limit: 40)) · \(sidebarTime)"`
    with its status dot as the item's image: a non-template 8 pt `circle.fill` in the accent for
    progress and queued, attention fill for needs attention, recording colour for recording, and no
    image otherwise; each image's accessibility description is the status in words ("Writing the
    recap", "Waiting its turn", "Needs attention", "Recording").
  - "Open Meetings" ⌘O, "Activity", "Settings…" ⌘,, "Quit Muninn" ⌘Q.

  The Record shortcut shows as the item's key equivalent: a `KeyboardShortcut?` built from
  `Settings.recordHotkey` (a letter or digit as itself, lowercased; F1–F12 as the
  `NSF1FunctionKey`… characters; modifiers mapped to `EventModifiers`), nil for anything else.
- [ ] **Step 4: Run the suite and build.** `swift test --package-path Packages/MuninnCore` → all
  pass; build the app → succeeds.
- [ ] **Step 5: Commit.** `Lead the menu bar menu with what Muninn is doing`

### Task 7: Call prompt and recording pill

**Depends on:** Tasks 2 and 3.

**Files:**
- Modify: `Muninn/Views/CallPromptPanel.swift` (`PanelHost` placement, `CallPromptPanel`,
  `CallPromptView`)
- Modify: `Muninn/Views/RecordingPill.swift`
- Modify: `Muninn/RecordingController.swift` (the pill panel gets
  `RememberedPosition(file: model.paths.pillFile)`)

**Interfaces:**
- Consumes: `PanelPlacement`, `ScreenArea`, `RememberedPosition`, `MuninnPaths.pillFile`,
  `RecordingController.recordHotkey`.
- Produces: `PanelHost.init(rootView:movableByBackground:resetsOnHide:place: @escaping (NSSize) -> NSPoint, onUserMove: ((NSPoint) -> Void)? = nil)`.

- [ ] **Step 1: Placement.** `PanelHost` asks `place` for the top-left each time it is first placed,
  and reports the top-left after a move it didn't make itself (`NSWindow.didMoveNotification`,
  debounced 0.5 s with `Debouncer`). `ScreenArea` is built from each `NSScreen`: `frame`,
  `visibleFrame`, and `besideNotch` from `auxiliaryTopLeftArea` and `auxiliaryTopRightArea`, each
  offset by `frame.origin` when it doesn't already lie inside `frame`.
  - Call prompt: the icon is the frame of the visible window in `NSApp.windows` whose class name is
    `NSStatusBarWindow`; `PanelPlacement.belowIcon` when it gives a point, otherwise
    `PanelPlacement.topRight` on the pointer's screen (decision 6).
  - Pill: `PanelPlacement.restored(position.load(), …)`, otherwise `PanelPlacement.topCentre` on the
    pointer's screen; `onUserMove` saves to the `RememberedPosition` (decision 7).
- [ ] **Step 2: Call prompt.** On glass (`.glassEffect(.regular, in: RoundedRectangle(cornerRadius: Radius.panel))`),
  no red anywhere:
  - offering: the calling app's icon (32 pt, from its bundle identifier; `phone` in secondary text
    when there is none), "Call in <app>", "Record this call?", and "Muninn records your microphone
    and <app>'s audio."; Record (prominent, accent) and Not this one; beside them the Record
    shortcut's symbols in secondary text, labelled "Record shortcut <symbols>" for accessibility;
  - the all-audio question: `exclamationmark.triangle.fill` in the attention fill, "Can't isolate
    <app>'s audio", "Record all system audio instead?", "Every sound this Mac plays is recorded,
    including notifications."; Record all audio and Cancel;
  - a notice: as today.
- [ ] **Step 3: Recording pill.** On glass (`.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))`).
  One row: the recording dot (`Theme.recording`, dimmed while paused; accessibility "Recording" or
  "Paused"); while starting, a small spinner and "Starting…"; otherwise the elapsed time, "Paused"
  in secondary text while paused, your level and (not for a conversation) the call's, each meter
  labelled "Your level" / "Call level" with the value "\(percent) percent", filled with
  `Theme.accent`; flag (`flag.fill`, the count beside it, label "Flag this moment"); pause or
  resume (`pause.fill` / `play.fill`, "Pause recording" / "Resume recording"); stop (`stop.fill`
  in `Theme.recording`, "Stop recording"). The warning icon with its tooltip goes: every
  interruption (today's `helpText` sentences) and the call-audio warning are lines under the row
  in `Theme.attentionText` on a `Theme.contentBackground` chip, wrapping, never truncated.
- [ ] **Step 4: Build** the app → succeeds.
- [ ] **Step 5: Commit.** `Anchor the call prompt under the menu bar icon and redo the recording pill`

### Task 8: Documentation, changelog and the increment's acceptance

**Depends on:** Tasks 4, 5, 6 and 7.

**Files:**
- Modify: `docs/setup.md` (section 3, Permissions)
- Modify: `CHANGELOG.md` (`## [Unreleased]`)

- [ ] **Step 1: Update `docs/setup.md` section 3.** The Notifications row: asked the first time
  Muninn has a recap ready or a meeting needs you, not at launch. The paragraph on Settings >
  Permissions: four permissions, the state of Microphone and Notifications, what macOS asks and
  what a denial looks like for System Audio Recording and Local Network, a button to each pane.
- [ ] **Step 2: Add CHANGELOG entries.** `### Added`: a Record shortcut, Control-Option-Command-R
  by default, that records the call Muninn offers or starts a conversation. `### Changed`: choose
  watched apps from a list and set shortcuts by typing them; the model pickers say which is fast
  and which is most accurate; Permissions shows all four permissions; the menu bar menu leads with
  what Muninn is doing and lists recent meetings with their status; the call prompt sits under the
  menu bar icon with the calling app's icon; the recording pill can pause, shows its warnings as
  text and remembers where you put it.
- [ ] **Step 3: Acceptance 7 for this increment's surfaces.** Every `Image(systemName:)` button in
  `RecordingPane.swift`, `ShortcutRecorder.swift`, `WatchListPicker.swift`, `PermissionsPane.swift`,
  `MenuBarContent.swift`, `CallPromptPanel.swift` and `RecordingPill.swift` has an
  `accessibilityLabel` (`rg -n 'Image\(systemName' <those files>`, then read each hit);
  `rg -n '[🚩⚠]' Muninn` finds nothing; every role-coloured text sits on `Theme.contentBackground`;
  `swift test --package-path Packages/MuninnCore --filter PaletteTests` passes.
- [ ] **Step 4: Commit.** `Document the recording surfaces and record them in the changelog`

## Check by hand (for the PR; the owner runs these, acceptance 8)

Where a check says so, quit Muninn first, then start it on a scratch settings folder:
`scratch=$(mktemp -d); mkdir "$scratch/muninn"; open --env XDG_CONFIG_HOME="$scratch" /Applications/Muninn.app`.

1. Recording settings: add an app with Add app…, add it again ("Already in the list"), remove one;
   an uninstalled default shows "Not installed". The model pickers show the new names.
2. Click Record's recorder and press ⌃⌥⌘R: nothing starts and the recorder keeps listening. Press
   ⌃⌥⌘F → "⌃⌥⌘F is already the flag shortcut"; ⇧A → "Add control, option or command"; ⌃⌥⌘G →
   saved. Esc cancels; switching to another app ends listening and ⌃⌥⌘G works again.
3. With ⌃⌥⌘G as Record: idle → a conversation starts; press again while it records → nothing; stop
   it. A call offered → the press records it. Decline a call, press → a conversation starts, not
   the call. During the all-audio question → nothing (acceptance 9).
4. With the call prompt showing, type Return in the call app's chat: nothing starts (acceptance 9).
5. The call prompt shows under Muninn's menu bar icon; with the icon hidden behind the notch or by
   a menu bar manager, at the top right of the screen with the pointer; on a second display, on
   that display.
6. The pill: pause, resume ("Paused" shows), flag (the count goes up); drag it, quit, relaunch,
   record → same place; with that display disconnected → top centre.
7. The menu: while recording, "Recording · <time>"; while processing, the step; "1 meeting needs
   attention" opens the list; a long notice stays one line and opens Activity; Recent lists five
   meetings with time and dot; Show live transcript only while recording; ⌘O, ⌘, and ⌘Q work and
   the Record shortcut shows on its item.
8. Permissions: four cards; each button opens the right pane; the Notifications state matches
   System Settings.
9. Every surface in light and dark at its minimum size, nothing truncated; the owner accepts the
   look.
10. On the scratch settings folder, made read-only (`chmod a-w "$scratch/muninn"`), set a shortcut:
    the recorder shows the old keys and the window card offers Try again; make it writable
    (`chmod u+w "$scratch/muninn"`), press Try again → the new keys are saved and registered.
