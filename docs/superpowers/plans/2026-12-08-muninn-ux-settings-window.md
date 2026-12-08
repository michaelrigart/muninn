# Muninn UX pass, increment 1: Settings window — implementation plan

> **For agentic workers:** run with the `plan-run` skill (subagent-driven). Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Status:** In progress
**Goal:** Settings becomes a sidebar window whose Engines and Accounts panes are cards with their own
status, and a failed save shows next to the field that caused it.
**Architecture:** The engine checks and their status lines live in MuninnCore (`EngineCheck`,
`EngineStatus`), unit tested with the existing URL stub; the app holds them in an
`EngineStatusModel` per Settings window. The Settings shell replaces the `TabView` with a
`NavigationSplitView`; Engines and Accounts move to a file each, the other panes stay in
`SettingsView.swift`.
**Tech stack:** Swift 5 language mode, SwiftUI with AppKit where needed, Swift Testing, macOS 26.
**Spec:** `docs/superpowers/specs/2026-11-03-muninn-ux-pass-design.md`, sections "Settings",
"Amendment for pull request 3" (items 2, 3 and 8) and "Increments (pull request 3)", item 1.

## Global constraints

- `MuninnCore` stays dependency-free. Swift 5 language mode. In the app target the settings type is
  `MuninnCore.Settings`.
- Copy: sentence case for every label, button and menu item; real ellipses (…) only where more input
  follows; "This Mac", "Network Mac", "Claude"; British spelling; "recap", never "summary".
- Colours, fonts, spacing and radii come from `Muninn/Design/Theme.swift` (`Theme`, `Space`,
  `Radius`); no hard-coded colours. Red is for recording only.
- Every icon-only control has an accessibility label; no emoji as interface; no fixed widths that
  truncate labels or names; the window works at its minimum size.
- Opening Settings sends nothing to Anthropic. The pane's checks write nothing to the Activity log.
- Build and test commands run outside the agent sandbox (AGENTS.md), with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`:
  - core: `swift test --package-path Packages/MuninnCore`
  - platform: `swift test --package-path Packages/MuninnPlatform`
  - app: `mise exec -- xcodegen generate`, then
    `xcodebuild -project Muninn.xcodeproj -scheme Muninn -configuration Debug -derivedDataPath build/dd.noindex -quiet build`
- Implementers run the suites for what they changed, never the full suite; the controller runs
  everything after the last task.

## Decisions this plan takes (rulings inside the spec)

1. **Window size.** The window is 720 points wide (sidebar 190). Its height follows the pane: each
   pane declares an ideal height (Engines 640, Accounts 600, Obsidian 560, Recording 600,
   Vocabulary 420, Permissions 420), clamped to 420–680 by the window; a longer pane scrolls.
2. **Where a failed save shows.** A text field (`DebouncedText`) and the client domains editor show
   the problem under themselves, keep the typed text, and outline the field in the attention fill
   until a save succeeds. Toggles, pickers and the default-engine radio snap back to the stored
   value, so their failure shows as today's card at the top of the pane.
3. **Check timing.** This Mac and the Network Mac are checked when the Engines pane appears, when
   their endpoint settings change, and on Test; timeout 5 s. A result for settings that have since
   changed is dropped.
4. **The Claude key's three states** live on `AppModel` as `claudeKey: ClaudeKeyState`;
   `claudeKeyPresent` stays as `claudeKey == .saved`, so the pipeline and status cards keep working.
5. **A new problem stage**, `ProblemStage.checkingEngine` ("checking the engine", area Engines), so a
   check that fails for an unknown reason doesn't read "while writing the recap".

## Review focus

1. A model or address edited while a check runs: the card shows the result for the latest settings,
   never a stale "Connected" (Task 4's generation counter; checked by hand in Task 4).
2. A model set without a tag (`llama3`) against a server listing `llama3:latest`: "Connected", not
   "isn't installed" (Task 1 test).
3. A Keychain read that fails: Claude's card says "Muninn couldn't read its saved key", not "No key
   saved"; saving a key afterwards clears it (Task 1 test for the line; Task 4 by hand).
4. A save that fails while typing: the typed text stays, the field stays marked, and a later change
   to the stored value elsewhere doesn't overwrite it; Try again saves it (Task 2, by hand).
5. A Network Mac that is asleep: the card shows "The Network Mac can't be reached" within about 5 s
   and the pane stays usable; closing Settings mid-check leaves no stray status (Task 1 test for the
   mapping; Task 4 by hand).

---

### Task 1: Engine checks in MuninnCore

**Depends on:** none.

**Files:**
- Create: `Packages/MuninnCore/Sources/MuninnCore/Engines/EngineCheck.swift`
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Engines/LLMClient.swift` (`LLMTransport`)
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Engines/ClaudeClient.swift` (shared constants)
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Problems/Problem.swift` (`ProblemStage`)
- Modify: `Packages/MuninnPlatform/Sources/MuninnSystem/StudioProbe.swift` (drop `endpointURL`)
- Test: `Packages/MuninnCore/Tests/MuninnCoreTests/EngineCheckTests.swift`
- Test: `Packages/MuninnPlatform/Tests/MuninnSystemTests/SystemTests.swift:111` (call the new URL
  function)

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
    - `public static func check(_ endpoint: EngineEndpoint, engine: EngineKind, claudeKeyPresent: Bool, session: URLSession) async -> EngineStatus`
    - `public static func checkClaude(apiKey: String, session: URLSession) async -> EngineStatus`
  - `ProblemStage.checkingEngine`
  - `ClaudeClient.modelsEndpoint` (`https://api.anthropic.com/v1/models`) and
    `ClaudeClient.apiVersion` (`"2026-10-21"`, the value `complete` sends today).

- [ ] **Step 1: Write the failing tests** in `EngineCheckTests.swift`, a `@Suite(.serialized)` with
  its own `URLProtocol` stub (`EngineCheckStub`, shaped like `LLMClientTests.swift`'s
  `StubURLProtocol`: `reset`, `requests`, `session()`). It must not share `StubURLProtocol`: its
  state is global and suites run in parallel.
  - `modelListURL`: Ollama base `http://127.0.0.1:11434` → `…/api/tags`; OpenAI-compatible base
    `http://h:1234/v1` → `http://h:1234/v1/models`; empty or `not a url` → `nil`.
  - `modelNames`: Ollama `{"models":[{"name":"qwen3:8b"},{"name":"llama3:latest"}]}` →
    `["qwen3:8b","llama3:latest"]`; OpenAI `{"data":[{"id":"gpt-oss-20b"}]}` → `["gpt-oss-20b"]`;
    `not json` → `nil`.
  - `lists`: `"qwen3:8b"` in `["qwen3:8b"]` → true; `"llama3"` in `["llama3:latest"]` → true;
    `"llama3"` in `["llama3:8b"]` → false; `"qwen3:8b"` in `["qwen3:14b"]` → false.
  - `check` This Mac, stub 200 with `qwen3:8b` listed → `.connected(model: "qwen3:8b")`, line
    `"Connected · qwen3:8b"`, tone `.success`.
  - `check` This Mac, model not listed → `.problem(p)` with `p.title == "The model qwen3:8b isn't installed"`.
  - `check` This Mac (API Ollama), stub failure `URLError(.cannotConnectToHost)` → line
    `"Ollama isn't running on This Mac"`, tone `.problem`.
  - `check` Network Mac, stub `URLError(.timedOut)` → line `"The Network Mac can't be reached"`.
  - `check` Network Mac with base URL `""` → `.noAddress`, line `"No address set"`, tone
    `.attention`, and `StubURLProtocol.requests` is empty.
  - `checkClaude`, stub 200 → `.reachable`, line `"Key saved · reachable"`; the request is a `GET`
    to `https://api.anthropic.com/v1/models` carrying `x-api-key: sk-test` and
    `anthropic-version: 2026-10-21`.
  - `checkClaude`, stub 401 with `{"type":"error","error":{"type":"authentication_error","message":"x"}}`
    → line `"Claude didn't accept the API key"`.
  - Lines and tones of the key states: `.key(.saved)` → `"Key saved"`, `.neutral`;
    `.key(.missing)` → `"No key saved"`, `.attention`; `.key(.unreadable)` →
    `"Muninn couldn't read its saved key"`, `.problem`; `.checking` → `"Checking…"`, `.neutral`.

- [ ] **Step 2: Run them to see them fail.** `swift test --package-path Packages/MuninnCore --filter EngineCheckTests` → fails to compile (`EngineCheck` undefined).

- [ ] **Step 3: Implement.**
  - `LLMTransport.get(_ url: URL, headers: [String: String], provider: Provider, timeout: TimeInterval, session: URLSession) async throws -> Data`,
    sharing one private send path with `post` so both map errors the same way
    (`LLMError.connection`, `LLMError.http` with `ProviderErrorClassifier`, `LLMError.decoding`).
  - `EngineCheck.modelListURL` is `StudioProbe.endpointURL`'s rule moved here (`api/tags` for
    Ollama, `v1/models` otherwise, through `EndpointURL.make`); `LiveEnvironmentProbe` calls it and
    its own `endpointURL` goes.
  - `lists`: exact match, or `model` has no `:` and `names` contains `model + ":latest"`.
  - `check`: no parsable base URL → `.noAddress` for `.studio`, `.problem(Problems.thisMacAddressInvalid())`
    for `.macbook`. Otherwise `GET` the model list with `timeout`; a thrown error, a body that
    doesn't parse (`LLMError.decoding`) or a non-2xx goes through
    `ProblemTranslator.problem(for:in:)` with `ProblemContext(stage: .checkingEngine, engine: engine, endpointAPI: endpoint.api, model: endpoint.model, claudeKeyPresent: claudeKeyPresent)`;
    a listed model → `.connected(model: endpoint.model)`; an unlisted one →
    `.problem(Problems.modelNotInstalled(model:engine:api:))`. Cancellation returns `.checking`.
  - `checkClaude`: `GET ClaudeClient.modelsEndpoint` with `x-api-key` and `anthropic-version`
    headers, provider `.anthropic`; 2xx → `.reachable`; errors through the translator with
    `engine: .claude`.
  - `ProblemStage.checkingEngine`: phrase `"checking the engine"`, area `.engines`.
  - `line`: `.problem(p)` → `p.title`; `.key(.unreadable)` → `Problems.keychainUnreadable().title`;
    the others as the tests pin them.

- [ ] **Step 4: Run the suites.** `swift test --package-path Packages/MuninnCore` and
  `swift test --package-path Packages/MuninnPlatform --filter SystemTests` → all pass.

- [ ] **Step 5: Commit.** `Check engines and describe their status in MuninnCore`

### Task 2: AppModel and field-level saves

**Depends on:** Task 1 (`ClaudeKeyState`).

**Files:**
- Modify: `Muninn/AppModel.swift` (`SettingsTab`, `claudeKey`, `refreshClaudeKey`, `saveSettings`)
- Modify: `Muninn/AppModel+Settings.swift`
- Modify: `Muninn/Views/SettingsFields.swift` (`DebouncedText`, `ClientDomainsEditor`)
- Modify: `Muninn/Views/SettingsView.swift` (call sites only; the shell is Task 3)

**Interfaces:**
- Consumes: `ClaudeKeyState`.
- Produces:
  - `enum SettingsTab: Hashable, CaseIterable { case engines, accounts, obsidian, recording, vocabulary, permissions }`
    with `var title: String` ("Engines", "Accounts", "Obsidian", "Recording", "Vocabulary",
    "Permissions"), `var symbol: String` (today's symbols; Vocabulary keeps
    `character.book.closed`) and `var idealHeight: CGFloat` (decision 1).
  - `AppModel.claudeKey: ClaudeKeyState` (`@Published private(set)`), and
    `var claudeKeyPresent: Bool { claudeKey == .saved }`.
  - `@discardableResult func AppModel.updateSettingsFromField(_ change: (inout MuninnCore.Settings) -> Void) -> Problem?`:
    saves like `updateSettings`; on failure records the problem in Activity (as `saveSettings`
    does) and returns it, without setting `settingsProblem`.
  - `DebouncedText(... commit: @escaping (String) -> Problem?)` and
    `ClientDomainsEditor(value:commit: @escaping ([String: String]) -> Problem?)`.

- [ ] **Step 1: Implement.** `saveSettings` and `updateSettingsFromField` share one private
  `persist(_:) -> Problem?`. `refreshClaudeKey` sets `.saved`, `.missing`, or `.unreadable` when
  `contains` throws. `DebouncedText.apply`: when `commit` returns a problem, restore `synced` to its
  value before the attempt, clear `ownCommit`, keep the text, and show the problem under the field
  as a compact `ProblemCard` whose Try again runs `apply()` again; outline the field with
  `Theme.attentionFill` while that problem stands. A successful save clears both. The client domains
  editor shows its problem under the editor the same way. Every existing `DebouncedText` and
  `ClientDomainsEditor` call site returns `model.updateSettingsFromField { … }`, or `nil` where it
  saves nothing. Rename `.dictionary` to `.vocabulary` everywhere.
- [ ] **Step 2: Build.** Regenerate and build the app (Global constraints) → succeeds with no new
  warnings. Run `swift test --package-path Packages/MuninnCore` → passes. By hand (review focus 4):
  make the settings folder read-only (`chmod a-w ~/.config/muninn`), type in Vocabulary → the
  problem shows under the field and the text stays; restore it (`chmod u+w ~/.config/muninn`) and
  press Try again → it saves.
- [ ] **Step 3: Commit.** `Show a failed settings save next to its field, and read the Claude key's three states`

### Task 3: Settings shell, Vocabulary and Obsidian

**Depends on:** Task 2 (`SettingsTab` metadata).

**Files:**
- Modify: `Muninn/Views/SettingsView.swift` (`SettingsView`, `DictionaryTab` → `VocabularyPane`,
  `ObsidianTab` copy)
- Modify: `Muninn/MuninnApp.swift` (the `Settings` scene: `.windowResizability(.contentSize)`)

**Interfaces:**
- Consumes: `SettingsTab.allCases`, `.title`, `.symbol`, `.idealHeight`; `model.settingsTab`.
- Produces: `SettingsView` shows `EnginesPane()` and `AccountsPane()` for those tabs (Tasks 4 and 5
  create them; until then this task keeps the current Engines and Accounts views in place under
  those names).

- [ ] **Step 1: Implement.** A `NavigationSplitView` with a non-collapsible sidebar list of
  `SettingsTab.allCases` (label and symbol), selection bound to `model.settingsTab`, width 190;
  the detail shows `model.settingsProblem`'s card on top (as today) and the selected pane, titled
  with the tab's title. Window width 720; height per decision 1. Vocabulary: pane title
  "Vocabulary", one field "Names and terms, one per line" and the help sentence "Muninn gives these
  to the speech model, so names and terms come out right." Obsidian: "Choose..." becomes
  "Choose…"; the remove-domain button gets the accessibility label "Remove this domain".
- [ ] **Step 2: Build** the app → succeeds. Open Settings from the menu bar and from a problem's
  "Engine settings" action (`showSettings(.engines)`): each opens on the right pane.
- [ ] **Step 3: Commit.** `Turn Settings into a sidebar window and rename Dictionary to Vocabulary`

### Task 4: Engines pane

**Depends on:** Tasks 1, 2 and 3.

**Files:**
- Create: `Muninn/Views/EnginesPane.swift` (`EnginesPane`, `EngineCard`, `EngineStatusModel`)
- Modify: `Muninn/Views/SettingsView.swift` (remove `EnginesTab`, `EndpointSection`,
  `ClaudeSection`; keep `SettingsIssue` and `SettingsIssueCard`, now internal)

**Interfaces:**
- Consumes: `EngineCheck`, `EngineStatus`, `ClaudeKeyState`, `AppModel.claudeKey`,
  `updateSettingsFromField`, `settingsBinding(\.defaultEngine)`.
- Produces: `@MainActor final class EngineStatusModel: ObservableObject` with
  `@Published private(set) var statuses: [EngineKind: EngineStatus]`,
  `func check(_ engine: EngineKind, settings: MuninnCore.Settings, claudeKeyPresent: Bool)` (This Mac
  and Network Mac only), `func testClaude(secrets: KeychainSecrets)`, and
  `func showKey(_ state: ClaudeKeyState)`. Each engine has a generation counter; a result whose
  generation is no longer current is dropped. It owns one ephemeral `URLSession` with
  `EngineCheck.timeout`, and cancels its tasks when the pane disappears.

- [ ] **Step 1: Implement.** One card per engine in a scroll view, in the order This Mac, Network Mac,
  Claude; each card has `Radius.card` corners and holds:
  - a radio button for the default engine (`largecircle.fill.circle` / `circle`, accessibility label
    "Use <engine> by default", selected trait when it is the default), the engine's name, and its
    description: This Mac "Writes the recap on this Mac with Ollama or another local model
    server."; Network Mac "Writes the recap on another Mac on your network."; Claude "Sends the
    transcript to Anthropic to write the recap.";
  - the status line: `ProgressView` while `.checking`, then `status.line` in the tone's colour
    (`Theme.secondaryText`, `Theme.success`, `Theme.attentionText`, `Theme.problem`), with no other
    action and no "Show in Activity"; and a Test button, disabled while checking;
  - always visible: Model; the Network Mac's Base URL with today's placeholder, validation and the
    help "Muninn skips the Network Mac until it has an address."; Claude's API key field with Save
    and Remove (placeholder "sk-ant-…" or "Replace the saved key"), whose failures keep today's
    problem card;
  - a disclosure "Advanced" holding, each with one sentence of help: API ("Ollama, or a server that
    speaks the OpenAI API."), This Mac's Base URL ("Where the model server listens; Ollama's is
    http://127.0.0.1:11434."), Keep alive ("How long the server keeps the model loaded after a
    recap, for example 10m."), Claude's Effort ("Higher thinks longer and costs more.").

  Under the cards, "Use LLM cleanup" with the help "Runs the transcript through an engine before the
  recap is written. It waits when no engine is available." Checks: This Mac and the Network Mac on
  appear (`.task(id:)` on each endpoint, so a change re-checks) and on Test; Claude's card shows
  `.key(model.claudeKey)` until Test, and again after a key is saved or removed.
- [ ] **Step 2: Build** the app → succeeds. By hand: with Ollama stopped, This Mac's card reads
  "Ollama isn't running on This Mac" within 5 s; start it and press Test → "Connected · <model>";
  change the model to one not pulled → "The model … isn't installed"; clear the Network Mac's
  address → "No address set"; Claude's card says "Key saved" or "No key saved" and only Test sends
  a request; review focus 1 by typing in Model while a check runs.
- [ ] **Step 3: Commit.** `Show each engine as a card with its status and a Test button`

### Task 5: Accounts pane

**Depends on:** Tasks 2 and 3.

**Files:**
- Create: `Muninn/Views/AccountsPane.swift` (today's `AccountsTab` logic, as cards)
- Modify: `Muninn/Views/SettingsView.swift` (remove `AccountsTab`)

**Interfaces:**
- Consumes: `updateSettingsFromField`, `SettingsIssue`, `SettingsIssueCard`, `SignInSheet` (as is).

- [ ] **Step 1: Implement.** A "You" card with "Your name" and its help sentence (today's text);
  then one card per account, each holding: the account's name as its title; its status line
  ("Signed in" in `Theme.success`, "Not signed in" in secondary text, "Sign-in expired" in
  attention, or the unreadable problem's title in problem colour); Sign in / Sign in again / Sign
  out as today; the fields Name, Client ID, Tenant, Vault area and "Your addresses (comma
  separated)"; that account's own problems (the unreadable sign-in, the expired sign-in with Sign
  in again, and its own issues, which are now kept per account id); and "Remove account…" at the
  card's foot. Below the cards, "Add account…". Copy: the removal alert's button becomes
  "Remove account". Behaviour (sign-in, sign-out, removal refusal, Keychain errors and their
  Activity entries) is unchanged.
- [ ] **Step 2: Build** the app → succeeds. By hand: add, sign in to, sign out of and remove an
  account; a removal refused for a busy meeting shows on that account's card.
- [ ] **Step 3: Commit.** `Show each account as a card with its own status and problems`

### Task 6: Documentation, changelog and the increment's acceptance

**Depends on:** Tasks 4 and 5.

**Files:**
- Modify: `docs/setup.md` (lines 181–212 and 279–284: field names, the Test button, the default
  engine radio, "Use LLM cleanup" under the Engines cards)
- Modify: `CHANGELOG.md` (`## [Unreleased]`, `### Changed`)

- [ ] **Step 1: Update `docs/setup.md`.** "There is no Test button" becomes how Test and the status
  line work (This Mac and the Network Mac checked when the pane opens, Claude only on Test); the
  default engine is the radio on each card; Base URL for This Mac sits under Advanced.
- [ ] **Step 2: Add CHANGELOG entries** under `### Changed`: Settings is a sidebar window; each
  engine is a card with its status and a Test button, and Claude is checked only when you test it;
  each account is a card with its own status and problems; a failed save shows next to the field;
  the Dictionary pane is now Vocabulary. Under `### Fixed`: Settings no longer shows "No key saved"
  when the Claude key can't be read.
- [ ] **Step 3: Acceptance 7 for this increment's surfaces.** Search the changed views for
  `Image(systemName:` buttons without `accessibilityLabel`; every status text uses a `Theme` colour
  that `PaletteTests` covers (`swift test --package-path Packages/MuninnCore --filter PaletteTests`
  passes); resize Settings to its minimum in light and dark: no truncated label or control.
- [ ] **Step 4: Commit.** `Document the Settings window and record it in the changelog`
