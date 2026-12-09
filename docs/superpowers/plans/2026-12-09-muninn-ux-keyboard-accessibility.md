# Muninn UX pass, increment 3: Keyboard, accessibility and copy — implementation plan

> **For agentic workers:** run with the `plan-run` skill (subagent-driven). Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Status:** Implemented — [PR #13](https://github.com/michaelrigart/muninn/pull/13)
**Goal:** The Meeting menu, the sign-in sheet's code expiry and "Copied", and an accessibility, copy
and minimum-size sweep over the Meetings, Activity and Live transcript windows, the sign-in sheet
and the Email recap sheet. The sweep changes no behaviour.
**Architecture:** The rules live in MuninnCore and are unit tested: which engine Regenerate uses and
its title, when Find is available, how a time is spoken, and how the code's expiry reads. The app
wires them: `MeetingDetail` publishes the shown meeting's actions as a focused scene value, and a
`CommandMenu` in `MeetingsCommands` reads it. Every menu item calls the action the toolbar or a
status card already calls.
**Tech stack:** Swift 5 language mode, SwiftUI with AppKit where needed, Swift Testing, macOS 26.
**Spec:** `docs/superpowers/specs/2026-11-03-muninn-ux-pass-design.md`, sections "Keyboard and
accessibility", "Settings" (Accounts: the sign-in sheet), "Copy style", "Amendment for pull
request 3" (items 1 and 5), "Increments (pull request 3)" item 3, acceptance 7, 8 and 9 (a space
and ⌘⌫ in a recap field), and "Left to the builder".
**Builds on:** increment 2, PR #12 (`feat/ux-pass-part-3-recording`, not merged; this branch stacks
on it). Increment 1, PR #11, merged.
**Size:** about 450 lines of non-test code: Task 1 ~60, Task 2 ~150, Task 3 ~110 (40 of them the
`CopyButton` move, counted twice), Task 4 ~120.

## Global constraints

- `MuninnCore` stays dependency-free. Swift 5 language mode. In the app target the settings type is
  `MuninnCore.Settings`.
- Copy: sentence case for every label, button and menu item; real ellipses (…) only where more
  input follows; "This Mac", "Network Mac", "Claude"; British spelling; "recap", never "summary".
- Colours, fonts, spacing and radii come from `Muninn/Design/Theme.swift` (`Theme`, `Space`,
  `Radius`); no hard-coded colours. Text in a role colour (success, attention, problem) sits on
  `Theme.contentBackground`, the background `PaletteTests` checks those colours against.
- Every icon-only control has an accessibility label; level meters expose their value; every status
  sign has text; no emoji as interface; no fixed widths that truncate labels or names.
- The sweep (Task 4, and the sign-in sheet's accessibility in Task 3) changes labels, values,
  traits, tooltips, copy and theme tokens only: no control, action, layout rule or state changes.
- Build and test commands run outside the agent sandbox (AGENTS.md), with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`:
  - core: `swift test --package-path Packages/MuninnCore`
  - app: `mise exec -- xcodegen generate`, then
    `xcodebuild -project Muninn.xcodeproj -scheme Muninn -configuration Debug -derivedDataPath build/dd.noindex -quiet build`
- Implementers run the suites for what they changed, never the full suite; the controller runs
  everything after the last task. Implementers can't launch the app: every check by hand goes to
  the PR's "Check by hand" list for the owner (end of this plan).

## Decisions this plan takes (rulings inside the spec)

1. **Menu titles.** "Regenerate with <engine>" ⌘R, "Email recap…" ⌘D, "File in Obsidian" ⌘E,
   "Play" or "Pause" (by the player's state) Space, "Find…" ⌘F, "Move to Trash…" ⌘⌫, in three
   groups: the recap's actions, then playback and find, then Move to Trash. The spec names the
   Obsidian item after its toolbar button; a menu item reads as a verb, and "File in Obsidian"
   matches the "Filed in Obsidian" card. The toolbar button's accessibility label becomes "File in
   Obsidian" too (Task 4). "Move to Trash…" keeps its ellipsis: the spec writes it so, and it asks
   before it acts.
2. **Space needs no gating; ⌘⌫ does.** Space: AppKit hands a space to an editable text view (a
   SwiftUI `TextField`'s field editor included) and to a focused button before it tries the main
   menu's key equivalents. Real key events, posted through the window server, confirmed it on the
   macOS 27.2 SDK: with an editable text view or a `TextField` first responder, the Space item did
   not fire and a space was typed; with a focused `NSButton`, Space pressed the button and the menu
   item did not fire; with no first responder, the Space item fired. So the Space item is a plain
   key equivalent. `PlaybackKeys` stays as it is: it still takes Space first wherever it does today,
   so a press never toggles twice. Where it doesn't (a popover, a focused control that ignores
   Space), the menu item plays or pauses, as the spec's "when no text field has focus" allows; like
   `PlaybackKeys`, it ignores a held key's repeats, as every Meeting menu item does. ⌘⌫: the main menu takes it before an editable
   text view, so `TextEditingKeys` (a local key-down monitor installed at launch) sends ⌘⌫ to the
   window when an editable text view is first responder, and amendment 5 holds. A first spike with
   synthetic events (`NSApp.postEvent`) showed ⌘⌫ reaching the text view; events posted through the
   window server showed the menu takes it. Acceptance 9 stays a check by hand.
3. **The menu acts on the meeting the Meetings window shows,** only while that window is key and no
   sheet covers it. `MeetingDetail` publishes `MeetingMenuActions` with `.focusedSceneValue`, and
   publishes nil while the Email recap sheet shows, so the menu is disabled with the Activity
   window, Settings or a sheet in front. Each item is disabled for the reason the toolbar gives,
   shown as its tooltip.
4. **Regenerate uses the engine Try again uses** (amendment 5): the meeting's requested engine,
   else the default. `MeetingCommands.regenerateEngine(for:defaultEngine:)` holds that rule and
   `MeetingStatusCards` uses it too, so the two can't drift. `model.regenerate` still asks before
   it replaces an edited recap.
5. **Find** switches to the Transcript tab and opens its find bar once the text view is in its
   window (`TranscriptController.requestFind()`, carried out on attach or layout like a pending
   reveal). The toolbar's Search button loses its own ⌘F (amendment 5) and calls `requestFind()`
   too. "There's no transcript yet" becomes `MeetingCommand.find`'s reason, shared by the menu,
   Search and Copy all.
6. **The code's expiry** reads "The code expires in 15 minutes", rounded to the nearest minute;
   "in 1 minute"; "in less than a minute" under 60 s; "The code has expired" at or past zero. It is
   counted from when Muninn received the code, refreshed every second, and the rule is
   `SignInText.expiry(remaining:)` in MuninnCore. An expired code still ends in today's problem
   card with Try again, from the authenticator.
7. **"Copied"** on the sign-in sheet comes from the Email recap sheet's `CopyButton`, moved to
   `Muninn/Design/CopyButton.swift` unchanged: it reads "Copied" for 1.5 s and announces it to
   VoiceOver.
8. **"Signed in" is primary text with a success-coloured icon.** Success text on the sheet's window
   background is about 4.3:1 in light mode, under AA; the icon only needs 3:1.
9. **Spoken times.** Accessibility labels and values that carry a time speak it
   ("1 minute 23 seconds") through `Timestamp.spoken(_:)`; tooltips and visible text keep
   `Timestamp.format`.
10. **Copy sweep.** "Searching…" and "Listening…" lose their ellipses (progress, not more input).
    "Change key…" keeps its (the spec's problem table writes it so, and the key is typed next).
    Section labels stay uppercase (the spec's Type table). "No recap yet." loses its full stop,
    like "No transcript yet". The engine menu's Claude line reads "Sends the transcript off this Mac
    to Anthropic".
11. **Left as they are** (behaviour, outside this increment): the speech-model preparation sign's
    fixed step, a wrapping meeting title field, VoiceOver announcements for read-along, and the
    Activity window's 24-hour times.

## Review focus

1. A space and ⌘⌫ typed into a recap field, the find bar, the Email recap sheet or a token's popover
   type or delete, and never play, pause or open Move to Trash (decision 2, with `TextEditingKeys`
   for ⌘⌫; check by hand 2).
2. The menu never acts on another window's content or under a sheet (decision 3; check by hand 4).
3. Find from the Recap tab lands in the Transcript tab's find bar (decision 5; check by hand 3).
4. Task 4 and Task 3's accessibility changes alter nothing but what assistive technology reads,
   tooltips, copy and theme tokens.

---

### Task 1: The menu's and the sweep's rules in MuninnCore

**Depends on:** none.

**Files:**
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Presentation/MeetingCommands.swift`
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Presentation/MeetingLabels.swift` (`Timestamp`)
- Create: `Packages/MuninnCore/Sources/MuninnCore/Presentation/SignInText.swift`
- Modify: `Packages/MuninnCore/Tests/MuninnCoreTests/MeetingCommandsTests.swift`,
  `Packages/MuninnCore/Tests/MuninnCoreTests/PresentationTests.swift`
- Modify: `Muninn/AppModel.swift` (`commandContext`, one parameter) so the app still builds

**Interfaces:**
- Produces:
  - `MeetingCommand.find` (a new case).
  - `MeetingCommandContext.hasTranscript: Bool`; the init gains `hasTranscript: Bool = false` as
    its last parameter, so existing callers compile.
  - `MeetingCommands.disabledReason(.find, c)`: `"There's no transcript yet"` when
    `!c.hasTranscript`, else nil.
  - `MeetingCommands.regenerateEngine(for meeting: Meeting, defaultEngine: EngineKind) -> EngineKind`:
    `meeting.requestedEngine ?? defaultEngine`.
  - `MeetingCommands.regenerateTitle(_ engine: EngineKind) -> String`:
    `"Regenerate with \(engine.displayName)"`.
  - `Timestamp.spoken(_ seconds: TimeInterval) -> String`: whole seconds truncated as `format`
    does (negative and non-finite as zero); hours, minutes and seconds that aren't zero, each
    "1 hour" / "2 hours" and so on, joined by a space; zero is "0 seconds".
  - `public enum SignInText` with `static func expiry(remaining: TimeInterval) -> String` (decision
    6): `remaining <= 0` → `"The code has expired"`; `< 60` → `"The code expires in less than a
    minute"`; otherwise `n = Int((remaining / 60).rounded())`, `"The code expires in 1 minute"` for
    1, else `"The code expires in \(n) minutes"`.
  - `AppModel.commandContext(for:hasRecap:includePreviousRecap:hasTranscript:)`, the new parameter
    defaulting to false and passed through.

- [ ] **Step 1: Write the failing tests.**
  - `MeetingCommandsTests`: `.find` with `hasTranscript: false` → `"There's no transcript yet"`;
    with `hasTranscript: true` → nil, also while the meeting is recording or summarizing (Find
    reads the transcript only). `regenerateEngine`: requested `.claude`, default `.macbook` →
    `.claude`; requested nil, default `.studio` → `.studio`. `regenerateTitle(.claude)` →
    `"Regenerate with Claude"`; `.macbook` → `"Regenerate with This Mac"`; `.studio` →
    `"Regenerate with Network Mac"`. Check `EngineKind`'s case names in `Model/Summary.swift` and
    use them.
  - `PresentationTests`: `Timestamp.spoken`: 0 → `"0 seconds"`; 1 → `"1 second"`; 83 →
    `"1 minute 23 seconds"`; 120 → `"2 minutes"`; 724.9 → `"12 minutes 4 seconds"`; 3600 →
    `"1 hour"`; 3725 → `"1 hour 2 minutes 5 seconds"`; 7261 → `"2 hours 1 minute 1 second"`; -3 →
    `"0 seconds"`; `.nan` → `"0 seconds"`. `SignInText.expiry`: 900 and 899 → `"The code expires
    in 15 minutes"`; 90 → `"… in 2 minutes"`; 89, 61 and 60 → `"… in 1 minute"`; 59 → `"The code
    expires in less than a minute"`; 0 and -5 → `"The code has expired"`.
- [ ] **Step 2: Run them to see them fail.**
  `swift test --package-path Packages/MuninnCore --filter "MeetingCommandsTests|PresentationTests"`
  → fails to compile.
- [ ] **Step 3: Implement** the Interfaces above. Add the `.find` case where `disabledReason`
  switches; if a test iterates `MeetingCommand.allCases`, keep its expectations true for `.find`.
- [ ] **Step 4: Run the suites.** `swift test --package-path Packages/MuninnCore` → all pass; build
  the app → succeeds.
- [ ] **Step 5: Commit.** `Add the Meeting menu's rules, spoken times and the code's expiry`

### Task 2: The Meeting menu

**Depends on:** Task 1 (`MeetingCommand.find`, `regenerateEngine`, `regenerateTitle`,
`commandContext(…hasTranscript:)`).

**Files:**
- Create: `Muninn/Meetings/MeetingMenu.swift`
- Modify: `Muninn/MuninnApp.swift` (`MeetingsCommands`)
- Modify: `Muninn/Views/MeetingDetail.swift`
- Modify: `Muninn/Meetings/MeetingToolbar.swift` (Search: ⌘F removed, `.find` reason,
  `requestFind()`)
- Modify: `Muninn/Meetings/TranscriptTextView.swift` (`TranscriptController`)
- Modify: `Muninn/Views/MeetingStatusCards.swift` (`regenerate` uses `regenerateEngine`)

**Interfaces:**
- Consumes: Task 1's.
- Produces:
  - `struct MeetingMenuActions` with `struct Item { var disabledReason: String?; var run: () -> Void }`
    and the fields `regenerateTitle: String`, `regenerate`, `emailRecap`, `obsidian`,
    `isPlaying: Bool`, `playPause`, `find`, `moveToTrash` (each an `Item`).
  - `extension FocusedValues { @Entry var meetingMenu: MeetingMenuActions? }`.
  - `TranscriptController.requestFind()`; `showFind()` becomes private.

- [ ] **Step 1: `TranscriptController.requestFind()`.** It records a pending find and carries it out
  at once when the text view is attached and in a window; otherwise `attach(_:layout:)` and
  `viewDidLayout()` carry it out (extend `viewDidLayout`'s guard; `attach` runs in `makeNSView`,
  before the view is in a window). Carrying it out calls today's `showFind()` body. The toolbar's
  Search button calls `requestFind()` and drops `.keyboardShortcut("f")`. Search and Copy all take
  their disabled reason from `MeetingCommands.disabledReason(.find, context)`, with `hasTranscript`
  passed into `commandContext` (the toolbar's `context` gains `hasTranscript: hasTranscript`), so
  the "There's no transcript yet" literal leaves the toolbar.
- [ ] **Step 2: `MeetingMenuActions` and the menu** in `MeetingMenu.swift`. In `MeetingsCommands`
  (`MuninnApp.swift`) add `CommandMenu("Meeting")`, reading `@FocusedValue(\.meetingMenu)`:
  - `actions?.regenerateTitle ?? "Regenerate"`, `.keyboardShortcut("r")`;
  - "Email recap…", `.keyboardShortcut("d")`;
  - "File in Obsidian", `.keyboardShortcut("e")`;
  - `Divider()`;
  - `actions?.isPlaying == true ? "Pause" : "Play"`, `.keyboardShortcut(.space, modifiers: [])`;
  - "Find…", `.keyboardShortcut("f")`;
  - `Divider()`;
  - "Move to Trash…", `.keyboardShortcut(.delete)` (⌘⌫).

  Each item runs `item.run()`, is disabled when `actions` is nil or the item has a reason, and shows
  the reason as its tooltip (`.help(ifPresent:)` from `MeetingToolbar.swift`).
- [ ] **Step 3: Publish the actions from `MeetingDetail`.** Build them from one
  `model.commandContext(for: meeting, hasRecap: summary != nil, hasTranscript: transcript != nil)`:
  - regenerate: engine `MeetingCommands.regenerateEngine(for: meeting, defaultEngine:
    model.settings.defaultEngine)`, title `regenerateTitle(engine)`, reason `.regenerate`, runs
    `model.regenerate(meeting.id, engine: engine)`;
  - emailRecap: reason `.emailRecap`, sets `showingEmailRecap = true` (what the toolbar button does);
  - obsidian: reason `.obsidian`, runs `model.exportToObsidian(meeting.id)`;
  - playPause: no reason when `canPlay`; otherwise "Stop the recording first" while the meeting
    records, else by the player's state for this meeting, read as `PlayerBar` reads it
    (`player.meetingID == meeting.id ? player.state : .loading`): "The recording for this meeting
    isn't available" when `.unavailable`, "The recording couldn't be loaded" when `.failed`, else
    "The recording is still loading". It runs `player.toggle()`, except that it returns at once
    when `if let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat`, so holding
    Space doesn't toggle over and over (`isARepeat` raises on any event but a key event, and a
    click on the menu item has a mouse event current);
    `isPlaying: player.isPlaying && canPlay`;
  - find: reason `.find`, sets `tab = .transcript`, then `transcriptController.requestFind()`;
  - moveToTrash: reason `.moveToTrash`, runs `model.trashMeeting(meeting.id)`.

  Attach `.focusedSceneValue(\.meetingMenu, showingEmailRecap ? nil : actions)` to the detail's
  outer view.
- [ ] **Step 4: One engine rule.** `MeetingStatusCards.regenerate(_:)` becomes
  `model.regenerate(meeting.id, engine: engine ?? MeetingCommands.regenerateEngine(for: meeting, defaultEngine: model.settings.defaultEngine))`.
- [ ] **Step 5: Build.** `swift test --package-path Packages/MuninnCore --filter MeetingCommandsTests`
  → pass; app build → succeeds, no new warnings in the touched files.
- [ ] **Step 6: Commit.** `Add the Meeting menu`

### Task 3: The sign-in sheet: the code's expiry and "Copied"

**Depends on:** Task 1 (`SignInText.expiry`).

**Files:**
- Create: `Muninn/Design/CopyButton.swift` (moved from `Muninn/Meetings/EmailRecapSheet.swift`)
- Modify: `Muninn/Meetings/EmailRecapSheet.swift` (the private `CopyButton` removed)
- Modify: `Muninn/Views/SignInSheet.swift`

- [ ] **Step 1: Move `CopyButton`** out of `EmailRecapSheet.swift` into `Muninn/Design/CopyButton.swift`
  unchanged except `private` → internal. The Email recap sheet uses it as before.
- [ ] **Step 2: The expiry.** `SignInFlow.Phase.waiting` carries the time the code expires:
  `.waiting(DeviceCodePrompt, expiresAt: Date)`, set to
  `Date().addingTimeInterval(TimeInterval(prompt.expiresIn))` when the prompt arrives. Under the
  code, a `TimelineView(.periodic(from: .now, by: 1))` shows
  `SignInText.expiry(remaining: expiresAt.timeIntervalSince(context.date))` in `Theme.meta` and
  `Theme.secondaryText`.
- [ ] **Step 3: "Copied".** The Copy button becomes
  `CopyButton(part: "code", help: "Copy the code", disabledReason: nil) { … }`, clearing the
  pasteboard and returning `setString`'s result.
- [ ] **Step 4: Accessibility and theme** (no behaviour): the code's `Text` gets
  `.accessibilityLabel` with its characters separated by spaces, so VoiceOver spells it; the
  `progress(_:)` row gets `.accessibilityElement(children: .combine)`; "Signed in" becomes a
  `Label` whose text is `Theme.primaryText` and whose icon is `Theme.success` (decision 8);
  `.foregroundStyle(.secondary)` → `Theme.secondaryText`; the title uses `Theme.subject` and gets
  `.accessibilityAddTraits(.isHeader)`; spacing and padding use `Space` (`16` → `Space.m`, `12` →
  `Space.s`, `6` → `Space.s`, `8` → `Space.s`, `.padding(20)` → `Space.l`). The width stays 440.
- [ ] **Step 5: Build** the app → succeeds.
- [ ] **Step 6: Commit.** `Show when the sign-in code expires and confirm the copy`

### Task 4: Accessibility and copy sweep

**Depends on:** Tasks 1 (`Timestamp.spoken`), 2 and 3 (they touch `MeetingToolbar.swift`,
`TranscriptTextView.swift` and `EmailRecapSheet.swift` first).

**Files:** the ones named below, and nothing else.

Read each site before changing it; if a change below would alter behaviour, layout or what a
sighted user sees beyond the named copy, skip it and say so in the report.

- [ ] **Step 1: Sidebar** (`Muninn/Meetings/Sidebar.swift`, `Muninn/Design/Chips.swift`).
  - Smart lists: the icon `.accessibilityHidden(true)`; the count `Text` hidden, the button
    `.accessibilityValue("\(count)")` when there is a count.
  - "Searching…" → "Searching".
  - The progress sign: `ProgressView(value: Double(step) / Double(PipelineStage.allCases.count))`
    and `.accessibilityValue("Step \(step) of \(PipelineStage.allCases.count)")`.
  - The row's title gets `.help(meeting.title)` (its `lineLimit(1)` cuts it first at the 220-pt
    minimum); the row's time text gets `.help` with the same string.
  - `Chip` gets `.help(text)`, so a client name cut by `lineLimit(1)` can still be read in full.
- [ ] **Step 2: Header** (`MeetingHeader.swift`, `HeaderChips.swift`).
  - The "+N" token: `.accessibilityLabel(n == 1 ? "1 more attendee" : "\(n) more attendees")`.
  - The events chooser's loading `ProgressView`: `.accessibilityLabel("Loading events")`.
  - The current event's row: `.accessibilityAddTraits(.isSelected)` when it is the current one.
- [ ] **Step 3: Toolbar and recap** (`MeetingToolbar.swift`, `RecapEditor.swift`,
  `RecapTokens.swift`).
  - The Claude line in the engine menu: "Sends the transcript off this Mac to Anthropic".
  - The engine menu: `.accessibilityLabel("Recap engine")`, `.accessibilityValue` the engine's
    name, or "None" before a recap engine is known.
  - The Obsidian toolbar button's `Label` title: "File in Obsidian" (decision 1).
  - "No recap yet." → "No recap yet".
  - `OwnerToken`: `.accessibilityLabel(owner.isEmpty ? "Owner" : "Owner: \(owner)")`; `DueToken`
    the same with "Due date" and the date it shows.
  - `SourceMark`: the tooltip stays "Play from 12:04" and becomes "Show 12:04 in the transcript"
    when it can't play; the accessibility label speaks the time ("Play from 12 minutes 4 seconds",
    "Show 12 minutes 4 seconds in the transcript").
- [ ] **Step 4: Transcript and player** (`TranscriptTextView.swift`, `PlayerBar.swift`).
  - The "Back to 12:04" button: `.accessibilityLabel("Back to \(Timestamp.spoken(time))")`.
  - Speed: `.accessibilityValue` the speed label it shows ("1.5×"); Mix: the mix's label.
  - Elapsed, remaining and position values: `Timestamp.spoken` instead of `Timestamp.format`.
  - The speaker lanes: `.accessibilityValue` "1 flagged moment" / "N flagged moments" when there
    are flags.
- [ ] **Step 5: Sheets, cards and the other windows** (`EmailRecapSheet.swift`, `StatusCard.swift`,
  `ActivityWindow.swift`, `LiveTranscriptWindow.swift`).
  - Email recap: the sheet's title `.accessibilityAddTraits(.isHeader)`; a people-search row's
    button `.accessibilityLabel(name.isEmpty ? "Add \(email)" : "Add \(name), \(email)")`.
  - Status card: the progress bar `.accessibilityLabel(title)`; the "More" menu `.help("More")`.
  - Activity: the meeting title link `.help(title)`.
  - Live transcript: "Listening…" → "Listening"; the "You" and "Call" section labels
    `.accessibilityAddTraits(.isHeader)`.
- [ ] **Step 6: Check.** `rg -n 'Image\(systemName' <the files above>` and read each hit: every
  icon-only control has a label, every decorative image is hidden. `rg -n '…' <the files above>
  Muninn/Views/SignInSheet.swift`: list each remaining hit in the report with the input that follows
  it (a sheet, a popover, a name to type); a hit with none loses its ellipsis.
  `rg -n -i '"[^"]*summary[^"]*"' <the same files>` finds no user-visible text. Build the app →
  succeeds.
- [ ] **Step 7: Commit.** `Label the Meetings, Activity and Live transcript windows for VoiceOver`

### Task 5: Documentation, changelog and the spec's status

**Depends on:** Tasks 2, 3 and 4.

**Files:**
- Modify: `docs/setup.md` (sections 5, 6, 8 and 9)
- Modify: `CHANGELOG.md` (`## [Unreleased]`)
- Modify: this plan's and the spec's `**Status:**` lines

- [ ] **Step 1: `docs/setup.md`.**
  - Sections 4 (the memory-pressure paragraph), 5 and 7 name the "Written by" menu, which is
    gone: each becomes the engine button in the meeting's toolbar; section 5 adds Meeting >
    Regenerate (⌘R) with the meeting's engine, and "summary toolbar" becomes the meeting's toolbar.
  - Section 6, the sign-in sheet: it shows the code, when the code expires and a Copy button that
    reads "Copied".
  - Section 8, '"To Obsidian" in the summary toolbar' → the Obsidian button in the meeting's
    toolbar, or Meeting > File in Obsidian (⌘E).
  - Section 9, the removal paragraph: "Move to Trash…" (the right-click menu in the list, the "…"
    menu in the toolbar, or Meeting > Move to Trash…, ⌘⌫) moves the meeting folder to the Trash,
    from where Finder can put it back; the disk space comes free once the Trash is emptied (the
    paragraph opens "To free the space"); "summary" → "recap". Keep the rest (refusals, Obsidian
    links, backups) and say the links work again once the meeting is put back.
- [ ] **Step 2: CHANGELOG.** `### Added`: a Meeting menu with shortcuts: Regenerate ⌘R, Email
  recap ⌘D, File in Obsidian ⌘E, Play or pause with Space, Find ⌘F and Move to Trash ⌘⌫.
  `### Changed`: the sign-in sheet says when its code expires and confirms the copy; VoiceOver
  reads the player's speed, mix and times, the meeting list's counts and progress, and the
  attendees left out of the header.
- [ ] **Step 3: Status lines.** This plan: `Implemented — PR #13 (predicted)`. The spec:
  `Implemented — PR #3 (pull request 1 of 3), PR #4 (pull request 2 of 3); pull request 3 in three
  increments: PR #11 (merged), PR #12 and PR #13 (predicted)`.
- [ ] **Step 4: Commit.** `Document the Meeting menu and mark the UX pass implemented`

## Check by hand (for the PR; the owner runs these, acceptance 8)

1. The Meeting menu on a ready meeting: each item does what its toolbar button or card does;
   "Regenerate with <engine>" names the meeting's engine, and asks first when the recap was
   edited; while the meeting is processing, the items are disabled and their tooltips say why.
2. Type a space and ⌘⌫ in a recap field, the meeting title, the sidebar's search field, the
   transcript's find bar, the Email recap sheet's subject and an owner token's popover: the text
   changes; nothing plays, pauses or asks to move to the Trash. With the transcript or the meeting
   list focused, Space plays and pauses (acceptance 9). With Full Keyboard Access on, Space on a
   focused toolbar button, the View picker or Back 15 seconds presses that control and doesn't
   toggle playback. Space in the due-date or account-and-client popover goes to its focused control
   or plays or pauses once; holding Space never toggles over and over. ⌘⌫ in a recap field with
   Caps Lock on deletes too. Typing fast in a recap field of a long meeting (about 90 minutes)
   doesn't stutter.
3. ⌘F on the Recap tab: the Transcript tab opens with its find bar focused. ⌘F on the Transcript
   tab: the find bar.
4. With the Activity window or Settings in front, or the Email recap sheet open, the Meeting menu
   is disabled, and Space in the Activity list doesn't touch playback.
5. ⌘⌫ with the meeting list focused: the Move to Trash question, with Cancel as the default.
6. Sign in to an account: the line under the code counts down the minutes; Copy reads "Copied"
   for a moment; VoiceOver spells the code.
7. VoiceOver over the Meetings window: speed, mix and times are spoken; smart lists read their
   counts; a processing row reads its step; "+N" reads "N more attendees".
8. Every window at its minimum size, light and dark: the Meetings window (820×560) on the
   Transcript tab keeps the View picker and sends the rest to the toolbar's overflow; the Email
   recap sheet fits a 560-high window; Activity (560×360) and Live transcript (360×300) truncate
   nothing; the owner accepts the look.
