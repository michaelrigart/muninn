# Muninn UX pass, increment 1: Settings window — implementation plan

> **For agentic workers:** run with the `plan-run` skill (subagent-driven). Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Status:** Implemented — PR #11 (predicted)
**Goal:** Settings becomes a sidebar window whose Engines and Accounts panes are cards with their own
status, and a failed save shows next to the field that caused it.
**Architecture:** The engine checks and their status lines live in MuninnCore (`EngineCheck`,
`EngineStatus`), unit tested with a URL stub; the app holds them in an `EngineStatusModel` per
Settings window. The Settings shell replaces the `TabView` with a `NavigationSplitView`; Engines
and Accounts move to a file each, the other panes stay in `SettingsView.swift`.
**Tech stack:** Swift 5 language mode, SwiftUI with AppKit where needed, Swift Testing, macOS 26.
**Spec:** `docs/superpowers/specs/2026-11-03-muninn-ux-pass-design.md`, sections "Settings",
"Amendment for pull request 3" (items 2, 3 and 8) and "Increments (pull request 3)", item 1.

## Global constraints

- `MuninnCore` stays dependency-free. Swift 5 language mode. In the app target the settings type is
  `MuninnCore.Settings`.
- Copy: sentence case for every label, button and menu item; real ellipses (…) only where more input
  follows; "This Mac", "Network Mac", "Claude"; British spelling; "recap", never "summary".
- Colours, fonts, spacing and radii come from `Muninn/Design/Theme.swift` (`Theme`, `Space`,
  `Radius`); no hard-coded colours. `Theme.recording` is for recording only.
- Text in a role colour (success, attention, problem) sits on `Theme.contentBackground`, the
  background `PaletteTests` checks those colours against.
- Every icon-only control has an accessibility label; every status sign has text; no emoji as
  interface; no fixed widths that truncate labels or names.
- Opening Settings sends nothing to Anthropic. The pane's checks write nothing to the Activity log.
- Build and test commands run outside the agent sandbox (AGENTS.md), with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`:
  - core: `swift test --package-path Packages/MuninnCore`
  - platform: `swift test --package-path Packages/MuninnPlatform`
  - app: `mise exec -- xcodegen generate`, then
    `xcodebuild -project Muninn.xcodeproj -scheme Muninn -configuration Debug -derivedDataPath build/dd.noindex -quiet build`
- Implementers run the suites for what they changed, never the full suite; the controller runs
  everything after the last task. Implementers can't launch the app: every check by hand in this
  plan goes to the PR's "Check by hand" list for the owner (end of this plan).

## Decisions this plan takes (rulings inside the spec)

1. **Window size.** The window is 720 points wide (sidebar 190) and not resizable by the user. Its
   height follows the pane: each pane declares an ideal height (Engines 640, Accounts 600, Obsidian
   560, Recording 600, Vocabulary 420, Permissions 420), clamped to 420–680; a longer pane scrolls.
2. **Where a failed save shows.** (Revised 2026-12-08: the review of the first design, which handed a
   field's failed edit to the window card when the field left the screen, stopped converging, and
   Michael chose this rework.) Muninn holds a text field's failed edit itself, keyed by the field's
   stable id (MuninnCore `HeldSettingsEdits`, unit tested). The Settings panes show the stored
   settings with the held edits applied, oldest first; the rest of the app uses the stored
   settings. Every save, by a field or a control, applies the held edits first and its own change
   last, so a newer edit always wins and no save reverts another; a successful save clears every
   held edit. A field whose id is held keeps its text, is outlined in the attention fill and shows a
   one-line notice under it; the window card shows the problem with Try again (saves the held edits)
   and Show in Activity. Leaving and reopening a pane changes nothing: the edit lives in the model.
   Toggles, pickers and the default-engine radio snap back on failure; the window card's Try again
   retries that change together with the held edits, unless a field's save failed after it (then
   the older control change is dropped, so it can't overwrite the newer field edit; the control
   already shows the stored value). The window card's Dismiss discards every held edit and the
   failed control change, as Dismiss dropped the failed change on main.
3. **Check timing.** This Mac and the Network Mac are checked when the Engines pane appears, when
   their endpoint settings change, and on Test; timeout 5 s. Each engine has a generation counter,
   and a result for an older generation is dropped.
4. **The Claude key's three states** live on `AppModel` as `claudeKey: ClaudeKeyState`;
   `claudeKeyPresent` stays as `claudeKey == .saved`, so the pipeline and status cards keep working.
5. **A new problem stage**, `ProblemStage.checkingEngine` ("checking the engine", area Engines), so a
   check that fails for an unknown reason doesn't read "while writing the recap".
6. **A failed model-list request never reads "isn't installed".** The list endpoints (the local
   servers' and Anthropic's) don't report missing models, so a non-2xx from them is translated
   without the model-not-found category (a 404 there means the wrong API kind or path).
7. **"Key saved" is in the success colour**, as the spec's colour table says; "No key saved" and "No
   address set" in attention; "Checking…" in secondary text.

## Review focus

1. A model or address edited while a check runs: the card shows the result for the latest settings,
   never a stale one (Task 4's generation counter; by hand, check 3).
2. A model set without a tag (`llama3`) against a server listing `llama3:latest`: "Connected", not
   "isn't installed" (Task 1 test).
3. A Keychain read that fails: Claude's card says "Muninn couldn't read its saved key", not "No key
   saved"; saving a key afterwards clears it (Task 1 test for the line; Task 4 for the wiring).
4. A save that fails while typing, then the owner switches pane, saves another setting, or uses
   another control on the same setting: the edit is never lost or reverted, and the newer edit wins
   (decision 2; `HeldSettingsEdits` tests; by hand, check 5).
5. A Network Mac that is asleep: the card shows "The Network Mac can't be reached" within about 5 s
   and the pane stays usable; closing Settings mid-check leaves no stray status (Task 1 test for the
   mapping; Task 4 cancels its tasks on disappear).

---

### Task 1: Engine checks in MuninnCore

**Depends on:** none.

**Files:**
- Create: `Packages/MuninnCore/Sources/MuninnCore/Engines/EngineCheck.swift`
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Engines/LLMClient.swift` (`LLMTransport`)
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Engines/ClaudeClient.swift` (shared constants)
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Problems/Problem.swift` (`ProblemStage`)
- Modify: `Packages/MuninnPlatform/Sources/MuninnSystem/StudioProbe.swift` (drop `endpointURL`)
- Create: `Packages/MuninnCore/Tests/MuninnCoreTests/EngineCheckTests.swift`
- Modify: `Packages/MuninnPlatform/Tests/MuninnSystemTests/SystemTests.swift:109-116` (its
  `endpointURL` cases move into `EngineCheckTests`)

**Interfaces:**
- Produces:
  - `public enum ClaudeKeyState: Equatable, Sendable { case saved, missing, unreadable }`
  - `public enum EngineStatus: Equatable, Sendable { case checking, connected(model: String), noAddress, key(ClaudeKeyState), reachable, problem(Problem) }`
    with `public var line: String` and `public var tone: EngineStatus.Tone`
    (`public enum Tone: Sendable { case neutral, success, attention, problem }`).
  - `public enum EngineCheck` with
    - `public static let timeout: TimeInterval = 5`
    - `public static func modelListURL(_ endpoint: EngineEndpoint) -> URL?`
    - `public static func modelNames(in data: Data, api: EndpointAPI) -> [String]?`
    - `public static func lists(_ model: String, in names: [String]) -> Bool`
    - `public static func check(_ endpoint: EngineEndpoint, engine: EngineKind, session: URLSession) async -> EngineStatus`
    - `public static func checkClaude(apiKey: String, session: URLSession) async -> EngineStatus`
  - `ProblemStage.checkingEngine`
  - `ClaudeClient.modelsEndpoint` (`https://api.anthropic.com/v1/models`) and
    `ClaudeClient.apiVersion` (`"2026-10-21"`, the value `complete` sends today, which now uses it).

- [ ] **Step 1: Write the failing tests** in `EngineCheckTests.swift`, a `@Suite(.serialized)` with
  its own `URLProtocol` stub (`EngineCheckStub`, shaped like `LLMClientTests.swift`'s
  `StubURLProtocol`: `reset`, `requests`, `session()`). It must not share `StubURLProtocol`: its
  state is global and suites run in parallel. Problem titles are compared with the catalogue
  (`Problems.….title`), not literals; `EngineStatus`'s own strings are the spec's copy and are
  pinned.
  - `modelListURL` (moved from `SystemTests`, keeping its cases): Ollama base
    `http://127.0.0.1:11434` → `…/api/tags`; OpenAI-compatible base `http://h:1234/v1` →
    `http://h:1234/v1/models`; empty or `not a url` → `nil`.
  - `modelNames`: Ollama `{"models":[{"name":"qwen3:8b"},{"name":"llama3:latest"}]}` →
    `["qwen3:8b","llama3:latest"]`; OpenAI `{"data":[{"id":"gpt-oss-20b"}]}` → `["gpt-oss-20b"]`;
    `not json` → `nil`.
  - `lists`: `"qwen3:8b"` in `["qwen3:8b"]` → true; `"llama3"` in `["llama3:latest"]` → true;
    `"llama3"` in `["llama3:8b"]` → false; `"qwen3:8b"` in `["qwen3:14b"]` → false.
  - `check` This Mac (Ollama), 200 with `qwen3:8b` listed → `.connected(model: "qwen3:8b")`, line
    `"Connected · qwen3:8b"`, tone `.success`.
  - `check` Network Mac (OpenAI-compatible, base `http://h:1234/v1`), 200 with
    `{"data":[{"id":"gpt-oss-20b"}]}` and model `gpt-oss-20b` → `.connected`; the one request is a
    `GET` to path `/v1/models`.
  - `check` This Mac, model not listed → line
    `== Problems.modelNotInstalled(model: "qwen3:8b", engine: .macbook, api: .ollama).title`.
  - `check` This Mac (Ollama), 404 → line `== Problems.somethingWentWrong(stage: .checkingEngine).title`
    (decision 6; also pins decision 5).
  - `check` This Mac (Ollama), `URLError(.cannotConnectToHost)` → line
    `== Problems.thisMacServerNotRunning(api: .ollama, claudeKeyPresent: false, waiting: false).title`,
    tone `.problem`.
  - `check` Network Mac, `URLError(.timedOut)` → line `== Problems.networkMacUnreachable().title`.
  - `check` Network Mac with base URL `""` → `.noAddress`, line `"No address set"`, tone
    `.attention`, and `EngineCheckStub.requests` is empty.
  - `checkClaude`, 200 → `.reachable`, line `"Key saved · reachable"`, tone `.success`; the request
    is a `GET` to `https://api.anthropic.com/v1/models` carrying `x-api-key: sk-test` and
    `anthropic-version: 2026-10-21`.
  - `checkClaude`, 401 with `{"type":"error","error":{"type":"authentication_error","message":"x"}}`
    → line `== Problems.claudeKeyRejected().title`.
  - Key states: `.key(.saved)` → `"Key saved"`, `.success`; `.key(.missing)` → `"No key saved"`,
    `.attention`; `.key(.unreadable)` → `Problems.keychainUnreadable().title`, `.problem`;
    `.checking` → `"Checking…"`, `.neutral`.

- [ ] **Step 2: Run them to see them fail.** `swift test --package-path Packages/MuninnCore --filter EngineCheckTests` → fails to compile (`EngineCheck` undefined).

- [ ] **Step 3: Implement.**
  - `LLMTransport.get(_ url: URL, headers: [String: String], provider: Provider, timeout: TimeInterval, session: URLSession) async throws -> Data`,
    sharing one private send path with `post` so both map errors the same way
    (`LLMError.connection`, `LLMError.http` with `ProviderErrorClassifier`, `LLMError.decoding`).
  - `EngineCheck.modelListURL` is `StudioProbe.endpointURL`'s rule moved here (`api/tags` for
    Ollama, `v1/models` otherwise, through `EndpointURL.make`); `LiveEnvironmentProbe` calls it and
    its own `endpointURL` goes.
  - `lists`: exact match, or `model` has no `:` and `names` contains `model + ":latest"`.
  - `check`: no parsable base URL → `.noAddress` for `.studio`,
    `.problem(Problems.thisMacAddressInvalid())` for `.macbook`. Otherwise `GET` the model list with
    `timeout`. Errors go through `ProblemTranslator.problem(for:in:)` with
    `ProblemContext(stage: .checkingEngine, engine: engine, endpointAPI: endpoint.api, model: endpoint.model)`;
    an `LLMError.http` whose category is `.modelNotFound` is passed on with `.unknown` instead
    (decision 6); a body that doesn't parse is `LLMError.decoding`. A listed model →
    `.connected(model: endpoint.model)`; an unlisted one →
    `.problem(Problems.modelNotInstalled(model:engine:api:))`. Cancellation returns `.checking`.
  - `checkClaude`: `GET ClaudeClient.modelsEndpoint` with `x-api-key` and `anthropic-version`,
    provider `.anthropic`; 2xx → `.reachable`; errors through the translator with
    `ProblemContext(stage: .checkingEngine, engine: .claude)`, with the same `.modelNotFound` remap.
  - `ProblemStage.checkingEngine`: phrase `"checking the engine"`, area `.engines`.
  - `line`: `.problem(p)` → `p.title`; `.key(.unreadable)` → `Problems.keychainUnreadable().title`;
    the others as the tests pin them.

- [ ] **Step 4: Run the suites.** `swift test --package-path Packages/MuninnCore` and
  `swift test --package-path Packages/MuninnPlatform --filter SystemTests` → all pass.

- [ ] **Step 5: Commit.** `Check engines and describe their status in MuninnCore`

### Task 2: AppModel and field-level saves

**Depends on:** Task 1 (`ClaudeKeyState`).

> Superseded in part: the field-level save below (`failedFieldSettings`, `keepFailedFieldEdit`,
> `commit: (String) -> Problem?`, the field's own problem card) was replaced by decision 2 as revised
> on 2026-12-08: `HeldSettingsEdits` in MuninnCore, `AppModel.updateSettingsFromField(_ id:_:)`,
> `editedSettings` and `retrySettings()`, fields keyed by a stable id. `SettingsTab` and `claudeKey`
> stand as written.

**Files:**
- Modify: `Muninn/AppModel.swift` (`SettingsTab`, `claudeKey`, `refreshClaudeKey`, `saveSettings`)
- Modify: `Muninn/AppModel+Settings.swift`
- Modify: `Muninn/Views/SettingsFields.swift` (`DebouncedText`, `ClientDomainsEditor`, a new
  environment value)
- Modify: `Muninn/Views/SettingsView.swift` (call sites and the `SettingsTab` case rename only; the
  shell is Task 3)

**Interfaces:**
- Consumes: `ClaudeKeyState`.
- Produces:
  - `enum SettingsTab: Hashable, CaseIterable { case engines, accounts, obsidian, recording, vocabulary, permissions }`
    with `var title: String` ("Engines", "Accounts", "Obsidian", "Recording", "Vocabulary",
    "Permissions"), `var symbol: String` (today's symbols; Vocabulary keeps
    `character.book.closed`) and `var idealHeight: CGFloat` (decision 1). Only this case is
    renamed: the stored setting `Settings.dictionary` keeps its name.
  - `AppModel.claudeKey: ClaudeKeyState` (`@Published private(set)`), and
    `var claudeKeyPresent: Bool { claudeKey == .saved }`.
  - `func AppModel.updateSettingsFromField(_ change: (inout MuninnCore.Settings) -> Void) -> Problem?`:
    saves like `updateSettings`; on failure records the problem in Activity, keeps the attempted
    settings in a private `failedFieldSettings` slot and returns the problem. It never touches
    `settingsProblem` or `failedSettings`.
  - `func AppModel.keepFailedFieldEdit(_ problem: Problem)`: moves `failedFieldSettings` into
    `failedSettings` and sets `settingsProblem`, so the window card shows and its Try again saves
    that edit.
  - `EnvironmentValues.keepFailedFieldEdit: ((Problem) -> Void)?` (default `nil`), which
    `DebouncedText` and `ClientDomainsEditor` call when they leave the screen with a failed edit.
  - `DebouncedText(... commit: @escaping (String) -> Problem?)` and
    `ClientDomainsEditor(value:commit: @escaping ([String: String]) -> Problem?)`.

- [ ] **Step 1: Implement.** `saveSettings` and `updateSettingsFromField` share one private
  `persist(_:) -> Problem?`; every successful save, by either path, clears `settingsProblem` and
  `failedSettings`. `refreshClaudeKey` sets `.saved`, `.missing`, or `.unreadable` when `contains`
  throws. `DebouncedText.apply`: when `commit` returns a problem, restore `synced` to its value
  before the attempt, clear `ownCommit`, keep the text, and show the problem under the field as a
  compact `ProblemCard` whose Try again runs `apply()`; outline the field with
  `Theme.attentionFill` while that problem stands; a successful save clears both. On disappear it
  applies any unsaved edit and, if the save on disappear fails, passes the problem to
  `keepFailedFieldEdit`. The client
  domains editor does the same under the editor. Every existing `DebouncedText` and
  `ClientDomainsEditor` call site returns `model.updateSettingsFromField { … }`, or `nil` where it
  saves nothing. The accounts helper that both the fields and the sign-in sheet's address merge use
  keeps the merge on `updateSettings` (window card on failure) and the fields on
  `updateSettingsFromField`.
- [ ] **Step 2: Build.** Regenerate and build the app (Global constraints) → succeeds with no new
  warnings.
- [ ] **Step 3: Commit.** `Show a failed settings save next to its field, and read the Claude key's three states`

### Task 3: Settings shell, Vocabulary and Obsidian

**Depends on:** Task 2 (`SettingsTab` metadata, `keepFailedFieldEdit`).

> Superseded in part: the shell no longer sets a `keepFailedFieldEdit` environment value; see
> decision 2 as revised.

**Files:**
- Modify: `Muninn/Views/SettingsView.swift` (`SettingsView`, `DictionaryTab` → `VocabularyPane`,
  `ObsidianTab` copy, `SettingsIssue` and `SettingsIssueCard` made internal)
- Modify: `Muninn/Views/SettingsFields.swift` (the remove-domain button's label)
- Modify: `Muninn/MuninnApp.swift` (the `Settings` scene: `.windowResizability(.contentSize)`)

**Interfaces:**
- Consumes: `SettingsTab.allCases`, `.title`, `.symbol`, `.idealHeight`; `model.settingsTab`;
  `keepFailedFieldEdit`.
- Produces: `SettingsIssue` and `SettingsIssueCard`, internal, for Tasks 4 and 5. The shell shows
  `EnginesTab()` and `AccountsTab()` (today's views, unchanged) for those tabs; Tasks 4 and 5
  replace them with `EnginesPane()` and `AccountsPane()`.

- [ ] **Step 1: Implement.** A `NavigationSplitView` with a non-collapsible sidebar list of
  `SettingsTab.allCases` (label and symbol), selection bound to `model.settingsTab`, width 190.
  The detail column owns the pane's title (the tab's title in `Theme.subject`), shows
  `model.settingsProblem`'s card under it (as today), then the selected pane; it sets the
  environment's `keepFailedFieldEdit` to `model.keepFailedFieldEdit`. Window size per decision 1.
  Vocabulary: one field "Names and terms, one per line" and the help sentence "Muninn gives these
  to the speech model, so names and terms come out right." Obsidian: "Choose..." becomes
  "Choose…"; the remove-domain button gets the accessibility label "Remove this domain".
- [ ] **Step 2: Build** the app → succeeds.
- [ ] **Step 3: Commit.** `Turn Settings into a sidebar window and rename Dictionary to Vocabulary`

### Task 4: Engines pane

**Depends on:** Tasks 1, 2 and 3.

**Files:**
- Create: `Muninn/Views/EnginesPane.swift` (`EnginesPane`, `EngineCard`, `EngineStatusModel`)
- Modify: `Muninn/Views/SettingsView.swift` (remove `EnginesTab`, `EndpointSection`,
  `ClaudeSection`; show `EnginesPane()`)

**Interfaces:**
- Consumes: `EngineCheck`, `EngineStatus`, `ClaudeKeyState`, `AppModel.claudeKey`,
  `AppModel.refreshClaudeKey()`, `updateSettingsFromField`, `settingsBinding(\.defaultEngine)`,
  `SettingsIssue`, `SettingsIssueCard`.
- Produces: `@MainActor final class EngineStatusModel: ObservableObject` with
  `@Published private(set) var statuses: [EngineKind: EngineStatus]`,
  `func check(_ engine: EngineKind, settings: MuninnCore.Settings)` (This Mac and Network Mac only),
  `func testClaude(secrets: KeychainSecrets)`, `func showKey(_ state: ClaudeKeyState)` and
  `func cancelAll()`. Each engine has a generation counter; `check`, `testClaude` and `showKey`
  bump it, and a result whose generation is no longer current is dropped. It owns one ephemeral
  `URLSession` with `EngineCheck.timeout`.

- [ ] **Step 1: Implement.** A scroll view of cards in the order This Mac, Network Mac, Claude, each
  filled with `Theme.contentBackground` with `Radius.card` corners. Each card holds:
  - a radio button for the default engine (`largecircle.fill.circle` / `circle`, accessibility label
    "Use <engine> by default", selected trait when it is the default), the engine's name, and its
    description: This Mac "Writes the recap on this Mac with Ollama or another local model
    server."; Network Mac "Writes the recap on another Mac on your network."; Claude "Sends the
    transcript to Anthropic to write the recap.";
  - the status line: while `.checking` a small `ProgressView` beside the text "Checking…", then
    `status.line` in the tone's colour (`Theme.secondaryText`, `Theme.success`,
    `Theme.attentionText`, `Theme.problem`), with no other action and no "Show in Activity"; and a
    Test button, disabled while checking;
  - rows as `LabeledContent` with the field's own label hidden, always visible: Model; the Network
    Mac's Base URL with today's placeholder, validation and the help "Muninn skips the Network Mac
    until it has an address."; Claude's API key field with Save and Remove (placeholder "sk-ant-…"
    or "Replace the saved key"), whose failures keep today's `SettingsIssueCard`;
  - a disclosure "Advanced" holding, each with one sentence of help: API ("Ollama, or a server that
    speaks the OpenAI API."), This Mac's Base URL ("Where the model server listens; Ollama's is
    http://127.0.0.1:11434."), Keep alive ("How long the server keeps the model loaded after a
    recap, for example 10m."), Claude's Effort ("Higher thinks longer and costs more.").

  Under the cards, "Use LLM cleanup" with the help "Runs the transcript through an engine before the
  recap is written. It waits when no engine is available." This Mac and the Network Mac are checked
  through `.task(id:)` on each endpoint (on appear and on every change) and on Test. Claude's card
  shows `.key(model.claudeKey)` until Test and follows every change of `model.claudeKey`; Save and
  Remove call `showKey` (which drops an in-flight Test) and `refreshClaudeKey()`. `testClaude` reads
  the key off the main actor, as `refreshClaudeKey` does: a read that throws gives
  `.key(.unreadable)`, a nil or empty key `.key(.missing)`, otherwise it runs `checkClaude`. The pane
  calls `cancelAll()` when it disappears.
- [ ] **Step 2: Build** the app → succeeds.
- [ ] **Step 3: Commit.** `Show each engine as a card with its status and a Test button`

### Task 5: Accounts pane

**Depends on:** Tasks 2 and 3.

**Files:**
- Create: `Muninn/Views/AccountsPane.swift` (today's `AccountsTab` logic, as cards)
- Modify: `Muninn/Views/SettingsView.swift` (remove `AccountsTab`; show `AccountsPane()`)

**Interfaces:**
- Consumes: `updateSettingsFromField`, `updateSettings`, `SettingsIssue`, `SettingsIssueCard`,
  `SignInSheet` (as is).

- [ ] **Step 1: Implement.** A scroll view of cards filled with `Theme.contentBackground` with
  `Radius.card` corners, rows as `LabeledContent` with the field's own label hidden. A "You" card
  with "Your name" and its help sentence (today's text); then one card per account, each holding:
  the account's name as its title; its status line ("Signed in" in `Theme.success`, "Not signed
  in" in secondary text, "Sign-in expired" in attention, or the unreadable problem's title in
  problem colour); Sign in / Sign in again / Sign out as today; the fields Name, Client ID, Tenant,
  Vault area and "Your addresses (comma separated)"; that account's own problems (the unreadable
  sign-in, the expired sign-in with Sign in again, and its own issues, now kept per account id);
  and "Remove account…" at the card's foot. Below the cards, "Add account…". Copy: the removal
  alert's button becomes "Remove account". Behaviour (sign-in, sign-out, removal refusal, Keychain
  errors and their Activity entries) is unchanged.
- [ ] **Step 2: Build** the app → succeeds.
- [ ] **Step 3: Commit.** `Show each account as a card with its own status and problems`

### Task 6: Documentation, changelog and the increment's acceptance

**Depends on:** Tasks 4 and 5.

**Files:**
- Modify: `docs/setup.md` (lines 181–212, 245–249, 274–284 and 292)
- Modify: `CHANGELOG.md` (`## [Unreleased]`)

- [ ] **Step 1: Update `docs/setup.md`.** "There is no Test button" becomes how Test and the status
  line work (This Mac and the Network Mac checked when the pane opens, Claude only on Test); the
  default engine is the radio on each card; This Mac's Base URL sits under Advanced; "Use LLM
  cleanup" sits under the Engines cards; "Add account…", "Remove account…" and "the account's card";
  "the card then shows 'Key saved'"; "Choose…".
- [ ] **Step 2: Add CHANGELOG entries.** `### Changed`: Settings is a sidebar window; each engine is
  a card with its status and a Test button, and Claude is checked only when you test it; each
  account is a card with its own status and problems; a failed save shows next to the field; the
  Dictionary pane is now Vocabulary. `### Fixed`: Settings no longer says there's no Claude key
  when the key can't be read.
- [ ] **Step 3: Acceptance 7 for this increment's surfaces.** Every `Image(systemName:)` button in
  `EnginesPane.swift`, `AccountsPane.swift`, `SettingsView.swift` and `SettingsFields.swift` has an
  `accessibilityLabel`
  (`rg -n 'Image\(systemName' Muninn/Views/EnginesPane.swift Muninn/Views/AccountsPane.swift Muninn/Views/SettingsView.swift Muninn/Views/SettingsFields.swift`,
  then read each hit); every role-coloured text sits on `Theme.contentBackground`;
  `swift test --package-path Packages/MuninnCore --filter PaletteTests` passes.
- [ ] **Step 4: Commit.** `Document the Settings window and record it in the changelog`

## Check by hand (for the PR; the owner runs these, acceptance 8)

Where a check says so, quit Muninn first, then start it on a scratch settings folder:
`scratch=$(mktemp -d); mkdir "$scratch/muninn"; open --env XDG_CONFIG_HOME="$scratch" /Applications/Muninn.app`
(with Muninn already running, `open` only activates it and ignores `--env`).

1. Every pane opens from the sidebar, from the menu bar's Settings… and from a problem's "Engine
   settings"; each fits the window in light and dark with no truncated label or control.
   Drag the sidebar divider: the sidebar doesn't collapse.
2. With Ollama stopped, This Mac's card reads "Ollama isn't running on This Mac" within 5 s; start
   it and press Test → "Connected · <model>"; set a model that isn't pulled → "The model … isn't
   installed".
3. Set the Network Mac to `http://10.255.255.1:11434`, and within 5 s change it to a working
   address: the card ends on "Connected", never on "can't be reached". Clear the address → "No
   address set".
4. Claude's card says "Key saved" or "No key saved"; Little Snitch shows no connection from Muninn
   to `api.anthropic.com` until Test, which then reads "Key saved · reachable".
5. On the scratch settings folder, made read-only (`chmod a-w "$scratch/muninn"`), type in Vocabulary:
   the field keeps the text, is outlined with a notice under it, and the window card shows the
   problem with Try again and Show in Activity. Switch to Engines and back, or close Settings and
   reopen it: the field still shows your text, outlined. Make the folder writable again
   (`chmod u+w "$scratch/muninn"`) and press Try again: the edit is saved and the outline goes. On
   Obsidian, with the folder read-only, type a vault path, then use Choose… once the folder is
   writable: the chosen folder is saved and stays.
6. Add, sign in to, sign out of and remove an account; a removal refused for a busy meeting shows on
   that account's card.
7. The owner accepts the look of the Settings window.
