# Tests for the paths that delete a meeting on their own — I1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Implemented — PR #9

**Goal:** Every meeting Muninn deletes without being asked goes through one tested MuninnCore
function that deletes only when no track holds audio; the probe it relies on is tested against real
`TrackWriter` files; Problem copy is asserted through its factory; the release dry-run suite does one
real signed build.

**Architecture:** `TrackProbe.probe(_:)` moves from the app target into MuninnAudio.
`InterruptedRecording.settle` in MuninnCore probes a meeting's tracks, asks `LaunchRecovery.decide`
and deletes, finishes or marks the meeting unreadable through `MeetingStore`. `AppModel` wraps it
with the real probe and keeps its meeting list in step; launch recovery and the controller's three
not-started sites call that wrapper. The dry-run suite's scenarios c, d, d2 and i move to the fast
build, behind a guard `xcodebuild` that fails any `--fast` scenario reaching a real build.

**Tech Stack:** Swift 5 language mode, Swift Testing, SwiftPM packages MuninnCore and
MuninnPlatform, XcodeGen, AVFoundation; bash 3.2 for the test script.

**Spec:** `docs/superpowers/specs/2026-12-05-deletion-path-tests-design.md` (increment I1, sections
1 to 4).

## Global Constraints

- Every `swift`, `xcodebuild` and `mise exec -- xcodegen` command, and
  `scripts/tests/test-release-dry-run` (its scenario a signs with the keychain), runs outside the
  agent sandbox, prefixed with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. A
  failure inside the sandbox says nothing about the code or the signing identity.
- `MuninnCore` stays dependency-free (Foundation only). Swift 5 language mode in every target.
- Swift code uses `AppIdentity.bundleIdentifier` for a log subsystem, never the literal.
- Every `xcodebuild` that compiles passes `-derivedDataPath build/dd.noindex`.
- Paths this plan may change, and no others: `Muninn/AppModel.swift`,
  `Muninn/RecordingController.swift`, `Packages/MuninnCore/Sources/MuninnCore/Pipeline/`,
  `Packages/MuninnCore/Sources/MuninnCore/Problems/`, `Packages/MuninnCore/Tests/`,
  `Packages/MuninnPlatform/Sources/MuninnAudio/`, `Packages/MuninnPlatform/Tests/`,
  `scripts/tests/test-release-dry-run`, `CHANGELOG.md`, `docs/superpowers/`.
  `scripts/release`, CI, `project.yml` and every other file stay as they are.
- The repository is public: no personal details, machine names or workflow tooling in code,
  comments or commit messages.
- Bash 3.2-compatible in the test script: no `mapfile`, associative arrays, `${x,,}` or `|&`.
- Exact copy: the unreadable explanation for `.endedBeforeStart` is `The recording ended before it
  had started, and the audio files can't be opened.`; for `.quit` it stays `Muninn quit while
  recording, and the audio files can't be opened.`

## Review Focus

1. A track whose modification date is before the meeting's `startedAt` (the clock moved): the
   meeting ends at `startedAt`, never before it. Test in Task 2.
2. The meeting folder is already gone when `settle` runs: every track probes `.missing`, the delete
   finds nothing and `settle` returns `.deleted` without throwing. Test in Task 2.
3. A stereo `TrackWriter` file copied before `close()`: it probes with its exact frame count, as mono
   does. Test in Task 1.
4. A zero-byte track file (a crash before the header was written): it probes `.unreadable`, so the
   meeting is kept and marked, never deleted. Test in Task 1.
5. A kept meeting from the controller's not-started sites is handed to processing at each of the
   three sites, not only from `performStop`: checked in Task 3's diff review and `rg`.

---

### Task 1: The probe in MuninnAudio

**Depends on:** none

**Files:**
- Create: `Packages/MuninnPlatform/Sources/MuninnAudio/TrackProbe+Probe.swift`
- Test: `Packages/MuninnPlatform/Tests/MuninnAudioTests/RecordingTests.swift` (beside the
  `TrackWriter` tests, reusing its private `makeBuffer` and `tempURL`)

**Interfaces:**
- Consumes: `TrackProbe` (MuninnCore, `Pipeline/LaunchRecovery.swift`), `TrackWriter(url:sampleRate:channels:)`,
  `append(_:)`, `close()`.
- Produces: `extension TrackProbe { public static func probe(_ url: URL) -> TrackProbe }` in
  MuninnAudio.

- [ ] **Step 1: Write the failing tests** in `RecordingTests.swift`. Each writes with `TrackWriter`
  at 48 kHz in 480-frame buffers (a sine, so the data is not all zero), and copies the file with
  `FileManager.copyItem` where noted, before calling `close()`.
  - `probeCountsFramesInACopyTakenBeforeClose`: mono, 10 appends; the copy probes `.frames(4_800)`.
  - `probeCountsFramesInAStereoCopyTakenBeforeClose`: `channels: 2`, stereo buffers, 9 appends;
    the copy probes `.frames(4_320)`.
  - `probeCountsWhatATruncatedCopyStillHolds`: mono, 10 appends, copy, then truncate the copy by
    4,000 bytes (`FileHandle(forWritingTo:).truncate(atOffset: size - 4_000)`); it probes
    `.frames(n)` with `0 < n && n < 4_800`.
  - `probeReportsAHeaderOnlyFileAsEmpty`: a `TrackWriter` with no append, then `close()`; probes
    `.frames(0)`.
  - `probeReportsANonexistentFileAsMissing`: a `tempURL()` never written probes `.missing`.
  - `probeReportsAZeroByteFileAsUnreadable`: an empty file probes `.unreadable`.
  - `probeReportsBytesThatAreNotAudioAsUnreadable`: `Data("not a caf file".utf8)` written to a
    `.caf` URL probes `.unreadable`.
  Remove every file the tests create (`defer`).

- [ ] **Step 2: Run them to see them fail**

  Run: `swift test --package-path Packages/MuninnPlatform --filter MuninnAudioTests`
  Expected: build error, `type 'TrackProbe' has no member 'probe'`.

- [ ] **Step 3: Implement `TrackProbe.probe(_ url: URL) -> TrackProbe`** in
  `TrackProbe+Probe.swift`, with the body of today's `AppModel.probe(_:)`
  (`Muninn/AppModel.swift:372-381`): `.missing` when no file exists at the path,
  `.frames(AVAudioFile(forReading:).length)` when it opens, `.unreadable` when it throws, logged
  with `Logger(subsystem: AppIdentity.bundleIdentifier, category: "recording")` and the file's
  `lastPathComponent` (public) and the error, as today. Keep today's doc comment.

- [ ] **Step 4: Run them to see them pass**

  Run: `swift test --package-path Packages/MuninnPlatform --filter MuninnAudioTests`
  Expected: all pass.

- [ ] **Step 5: Revert check.** Make the body `return .frames(0)`, run Step 4's command, see the
  frame-count, missing and unreadable tests fail; restore the body and see them pass.

- [ ] **Step 6: Commit** `TrackProbe+Probe.swift` and `RecordingTests.swift`: "Probe audio tracks
  in MuninnAudio and test them against TrackWriter files".

### Task 2: One function for every deletion Muninn makes on its own

**Depends on:** none

**Files:**
- Create: `Packages/MuninnCore/Sources/MuninnCore/Pipeline/InterruptedRecording.swift`
- Modify: `Packages/MuninnCore/Sources/MuninnCore/Problems/Problems.swift:146-148`
- Create: `Packages/MuninnCore/Tests/MuninnCoreTests/InterruptedRecordingTests.swift`
- Modify: `Packages/MuninnCore/Tests/MuninnCoreTests/ProblemTests.swift` (the catalogue list near
  line 43, the severity and actions table near line 206)

**Interfaces:**
- Consumes: `MeetingStore` (`audioURL(_:track:)`, `delete(_:)`, `update(_:_:)`, `directory(_:)`),
  `LaunchRecovery.decide(_:)`, `RecoveryAction`, `TrackProbe`, `MeetingActions.finishRecording(_:endedAt:)`.
- Produces:
  ```swift
  public enum InterruptedRecording {
      public enum Cause: Equatable, Sendable { case quit, endedBeforeStart }
      public enum Settled: Equatable, Sendable { case deleted, finished(Meeting), unreadable(Meeting) }
      public struct Failure: Error {
          public let decision: RecoveryAction
          public let error: any Error
      }
      public static func settle(_ id: MeetingID, in store: MeetingStore, cause: Cause,
                                probe: (URL) -> TrackProbe) throws(Failure) -> Settled
  }
  ```
  and `Problems.recordingUnreadable(_ cause: InterruptedRecording.Cause = .quit, details: ProblemDetails = ProblemDetails()) -> Problem`.

- [ ] **Step 1: Write the failing tests** in `InterruptedRecordingTests.swift`. Each test makes a
  `MeetingStore` on a fresh temporary folder (removed in `defer`), creates a meeting with status
  `.recording` and a fixed `startedAt` through `store.create`, writes the track files a case needs
  (any bytes; the stub probe decides what they hold) and passes a stub probe that maps
  `store.audioURL(id, track:)` to a `TrackProbe`. A local `meeting(_:)` builder follows
  `StorageTests.meeting(_:)` with `status: .recording`.
  - `deletesWhenEveryTrackIsMissing`, `deletesWhenEveryTrackIsEmpty`,
    `deletesWhenOneTrackIsEmptyAndOneIsMissing`: `settle` returns `.deleted` and
    `store.exists(id)` is false.
  - `deletesWithoutErrorWhenTheFolderIsAlreadyGone`: no `create`; both tracks `.missing`; returns
    `.deleted`.
  - `keepsAndFinishesAMeetingWithAudio`: `.mic` `.frames(0)` with its file dated
    `startedAt + 30`, `.system` `.frames(4_800)` with its file dated `startedAt + 60` (a call with
    the microphone muted); returns `.finished(m)` with `m.status == .transcribing` and
    `m.endedAt == startedAt + 60`, the newest of the two; the folder exists and `store.load(id)`
    equals `m`.
  - `neverEndsBeforeTheMeetingStarted`: `.mic` `.frames(4_800)` dated `startedAt - 60`, `.system`
    `.missing`; `m.endedAt == startedAt`.
  - `keepsAnUnreadableTrackAndExplainsTheQuit`: `.mic` `.unreadable`, `.system` `.missing`,
    cause `.quit`; returns `.unreadable(m)` with
    `m.status == .failed(Problems.recordingUnreadable(.quit, details: ProblemDetails(stage: .recording)))`;
    the folder exists.
  - `keepsAnUnreadableTrackBesideAudioAndExplainsTheEarlyEnd`: `.mic` `.frames(4_800)`, `.system`
    `.unreadable`, cause `.endedBeforeStart`; returns `.unreadable(m)` with the
    `.endedBeforeStart` problem; the folder exists.
  - `throwsTheDecisionWhenTheMeetingFileIsMissing`: create the folder and `audio/mic.caf` by hand,
    no `meeting.json`; `.mic` `.frames(4_800)`; `let failure = #expect(throws:
    InterruptedRecording.Failure.self) { … }` and `failure?.decision == .transcribe`; the folder
    still exists.
  In `ProblemTests.swift`: add `Problems.recordingUnreadable(.endedBeforeStart)` to the catalogue
  list, its row `(Problems.recordingUnreadable(.endedBeforeStart), .problem, [])` to the table, and
  `explainsAnUnreadableRecordingByItsCause`, which expects each cause's explanation to equal the
  exact copy under Global Constraints.

- [ ] **Step 2: Run them to see them fail**

  Run: `swift test --package-path Packages/MuninnCore --filter 'InterruptedRecording|ProblemTests'`
  Expected: build error, `cannot find 'InterruptedRecording' in scope`.

- [ ] **Step 3: Add the cause to `Problems.recordingUnreadable`**: the signature under Produces;
  `.quit` keeps today's explanation, `.endedBeforeStart` uses the new one; title, severity and
  actions unchanged.

- [ ] **Step 4: Implement `InterruptedRecording.settle`** in `InterruptedRecording.swift`, next to
  `LaunchRecovery`:
  - probe `[Track.mic, Track.system]` (the one place that lists them) through
    `store.audioURL(id, track:)` and `LaunchRecovery.decide`;
  - `endedAt`: the newest `.modificationDate` among the tracks whose probe is not `.missing`, or
    `Date()` when none has one, then `max(that, meeting.startedAt)` inside the `update` closure,
    where the meeting is read;
  - `.delete` → `store.delete(id)`, `.deleted`;
  - `.transcribe` → `store.update(id) { $0 = MeetingActions.finishRecording($0, endedAt: …) }`,
    `.finished(meeting)`;
  - `.markUnreadable` → `store.update(id)` setting
    `status = .failed(Problems.recordingUnreadable(cause, details: ProblemDetails(stage: .recording)))`
    and `endedAt`, `.unreadable(meeting)`;
  - a store error is thrown as `Failure(decision: <the action>, error: <the store's error>)`.
  A doc comment states the invariant: the only code that deletes a meeting without the user asking,
  and only when no existing track holds audio.

- [ ] **Step 5: Run them to see them pass**

  Run: `swift test --package-path Packages/MuninnCore --filter 'InterruptedRecording|ProblemTests|LaunchRecovery'`
  Expected: all pass.

- [ ] **Step 6: Revert checks.** (a) Make `.transcribe` delete the folder and return `.deleted`; see
  `keepsAndFinishesAMeetingWithAudio` fail; restore. (b) Throw the `.transcribe` path's store error
  as `Failure(decision: .delete, …)`; see `throwsTheDecisionWhenTheMeetingFileIsMissing` fail;
  restore.

- [ ] **Step 7: Commit** the four files: "Settle interrupted recordings through one tested
  function".

### Task 3: Route the app's automatic deletions through `settle`

**Depends on:** Task 1, Task 2

**Files:**
- Modify: `Muninn/AppModel.swift` (`recoverInterruptedMeetings` and `probe`, lines 327-381; the
  imports)
- Modify: `Muninn/RecordingController.swift` (`runStart` near line 298, `discard` and
  `discardPending` near lines 344-380, `performStop` near line 469)
- Modify: `CHANGELOG.md`

**Interfaces:**
- Consumes: `InterruptedRecording.settle`, `.Cause`, `.Settled`, `.Failure` (Task 2);
  `TrackProbe.probe` (Task 1).
- Produces: `AppModel.settleInterrupted(_ id: MeetingID, cause: InterruptedRecording.Cause) throws(InterruptedRecording.Failure) -> InterruptedRecording.Settled`
  in `AppModel.swift`, without `@discardableResult`: a caller that ignores a kept meeting gets a
  warning.

- [ ] **Step 1: Add `AppModel.settleInterrupted`** in `AppModel.swift`: calls
  `InterruptedRecording.settle(id, in: store, cause: cause, probe: TrackProbe.probe)`; on `.deleted`
  removes the meeting from `meetings`; on `.finished(m)` or `.unreadable(m)` calls `apply(m)`;
  returns the result and lets the `Failure` through. Replace `import AVFoundation` with
  `import MuninnAudio` (nothing else in the file uses AVFoundation).

- [ ] **Step 2: Shrink `recoverInterruptedMeetings` onto it.** The `.recording` case calls
  `settleInterrupted(meeting.id, cause: .quit)`: `.deleted` records "Removed an empty interrupted
  recording", `.finished` appends the id and records "Recovered an interrupted recording",
  `.unreadable` records nothing (`apply` records the failed status); a `Failure` is logged as today
  ("Recovering meeting … failed"). Delete `AppModel.probe(_:)`. Keep the doc comment, reworded to
  name `settle`.

- [ ] **Step 3: Replace `RecordingController.discard(_:)`** with
  `private func settleUnstarted(_ id: MeetingID) -> MeetingID?`: calls
  `model.settleInterrupted(id, cause: .endedBeforeStart)`.
  - `.deleted` → `nil`, no Activity entry (as `discard` today);
  - `.finished(m)` → records "Recording stopped · \(DurationText.short(length))" with `length`
    from `m.startedAt` to `m.endedAt`, as the started branch does, and returns `id`;
  - `.unreadable` → `nil`;
  - a `Failure` whose decision is `.delete` logs "Removing the unused meeting … failed" and posts
    `ProblemTranslator.problem(for: failure.error, in: ProblemContext(stage: .deletingMeeting))`;
    any other decision logs "Saving the meeting end failed" and posts
    `ProblemTranslator.problem(for: failure.error, in: ProblemContext(stage: .recording, subject: "the end of the recording"))`;
    either way `model.reloadMeetings()`, and returns `nil`.

- [ ] **Step 4: Call it at the three sites.**
  - `performStop`, not-started branch: `finished = settleUnstarted(id)`.
  - `runStart`, process tap unavailable after the call ended: `let kept = settleUnstarted(id)`,
    `send(.stopped)`, then `if let kept { model.process(kept) }`.
  - `discardPending`: `if let kept = settleUnstarted(id) { model.process(kept) }`.
  Started recordings keep their own path untouched.

- [ ] **Step 5: CHANGELOG.** Under `## [Unreleased]` add:
  ```
  ### Changed

  - A recording stopped while it was still starting is kept and transcribed when it already holds
    audio, instead of being deleted.
  ```

- [ ] **Step 6: Check.**
  Run: `rg 'store\.delete' Muninn` — Expected: no output.
  Run: `mise exec -- xcodegen generate`, then the signed Debug build
  `xcodebuild -project Muninn.xcodeproj -scheme Muninn -configuration Debug -derivedDataPath build/dd.noindex -quiet build`
  (never an ad hoc build into `build/dd.noindex`) — Expected: exit 0, no warnings from the changed
  files.
  Run: `/usr/bin/python3 scripts/changelog.py check-unreleased` — Expected: exit 0 (it exits 1
  when `[Unreleased]` has no entry).

- [ ] **Step 7: Commit** the three files: "Delete a meeting on its own only through settle".

### Task 4: Problem copy through the factory, and no smoke tests

**Depends on:** none

**Files:**
- Modify: `Packages/MuninnCore/Tests/MuninnCoreTests/{ReachabilityTrackerTests,ProcessingDisplayTests,ActivityTests,PipelineTests,ProblemTranslatorTests}.swift`,
  `Packages/MuninnPlatform/Tests/MuninnSystemTests/SystemTests.swift`
- Delete: `Packages/MuninnCore/Tests/MuninnCoreTests/SmokeTests.swift`,
  `Packages/MuninnPlatform/Tests/MuninnAudioTests/SmokeTests.swift`,
  `Packages/MuninnPlatform/Tests/MuninnSpeechTests/SmokeTests.swift`
- Possibly modify: `Packages/MuninnCore/Tests/MuninnCoreTests/ProblemTests.swift` (decision 6 moves)

**Interfaces:**
- Consumes: the `Problems.*` factories in `Problems/Problems.swift`.
- Produces: nothing new.

- [ ] **Step 1: Replace the literals.** In the six files, every expectation that compares a
  Problem's `title` or `explanation`, or a value the code under test takes from one (an Activity
  entry's `message`, `ProcessingDisplay.attentionReason`), with a string literal compares it with
  the factory call that produces it instead, with the arguments the code under test passes: for
  example `Problems.thisMacServerNotRunning(api: .ollama, claudeKeyPresent: …, waiting: …).title`,
  `Problems.claudeBusy().title`, `Problems.keychainUnreadable().title`,
  `Problems.signInUnreadable(account: "Work").title`, `Problems.diarisationDegraded(mode: …).title`.
  - A positive `contains`/`hasSuffix` that checks an argument or a wrapper reached the text becomes
    equality with the factory called with those arguments: for example
    `ProblemTranslatorTests` lines 66 and 68 become `== Problems.speechModelUnavailable(model:
    "parakeet").explanation` and `(model: "the speech model")`, line 88 the
    `Problems.modelNotInstalled(…)` explanation, `PipelineTests` line 1314 the
    `Problems.regenerationFailed(…)` explanation for the failure the test injects.
  - Negative leak and redaction checks stay exactly as they are (`!contains("sk-ant-api03")`,
    `contains(Redaction.marker)`, `!contains("SummarizerFailure")` and the like), beside the new
    equality where there is one.
  - Literals that are not Problem copy stay: Activity info lines ("Recap written by …",
    "Transcribed …"), the reachability "… answering again" lines, meeting titles, details fields.
  - Only an assertion whose value no factory call reproduces moves to `ProblemTests`, as a literal
    there (spec decision 6); name each move in the commit message.

- [ ] **Step 2: Delete the three `SmokeTests.swift` files.**

- [ ] **Step 3: Check.**
  Run: `swift test --package-path Packages/MuninnCore` and
  `swift test --package-path Packages/MuninnPlatform` — Expected: all pass; against the counts
  taken just before this task, three fewer tests, plus one per test added to `ProblemTests`.
  Run: `rg -F -e "Ollama isn't running on This Mac" -e "Claude is busy right now" -e "The model server on This Mac isn't running" Packages/MuninnCore/Tests Packages/MuninnPlatform/Tests`
  — Expected: hits only in `ProblemTests.swift`.
  Run: `fd SmokeTests.swift Packages` — Expected: no output.
  Revert check, on one replaced assertion in `ProblemTranslatorTests`: change the factory call to a
  different factory (`Problems.claudeUnreachable()` for `claudeBusy()`), see it fail, restore.

- [ ] **Step 4: Commit** the changed and deleted files: "Assert Problem copy through its factory
  and drop the smoke tests".

### Task 5: One real build in the release dry-run suite

**Depends on:** Task 1, Task 2, Task 3 (scenario a builds the app from the working tree, so the
suite runs on the finished app code; Task 4 changes only package tests, which that build does not
compile)

**Files:**
- Modify: `scripts/tests/test-release-dry-run` (stubs near lines 275-310, `new_scenario` at 315,
  `run_release` at 426; scenarios c at 717, d at 759, d2 at 803, i at 1210)

**Interfaces:**
- Consumes: `$fast_build`, `new_scenario <name> [--fast]`, `run_release`, `fail`, `$STUB_DIR`, `$dir`.
- Produces: `$base_path`, `$fast_guard`.

- [ ] **Step 0: Baseline (done before Task 1).** On the branch at `bde820f`, whose code equals
  `main`'s: `475 of 475 cases passed`, `real 686.40` seconds. Nothing to run.

- [ ] **Step 1: Add the guard.** After `export PATH="$bin:$PATH"` set `base_path="$PATH"`. Beside
  the other stubs add `fast_guard="$work/fast-guard"` with an `xcodebuild` that prints `Xcode stub`
  for `-version` and otherwise prints `xcodebuild guard: a --fast scenario reached a real build` to
  stderr, touches `"$STUB_DIR/real-build"` and exits 1. At the start of `new_scenario`, set
  `PATH="$fast_guard:$base_path"` when `$2` is `--fast` and `PATH="$base_path"` otherwise. At the end
  of `run_release`, when `"$STUB_DIR/real-build"` exists, remove it and call
  `fail "$(basename "$dir"): a --fast scenario reached a real build"`. Update `new_scenario`'s
  comment to say what `--fast` now also does.

- [ ] **Step 2: Move the four scenarios.** `new_scenario resume`, `publish`, `incomplete` and
  `oldrelease` gain `--fast`; their eight `run_release` calls (c: four, d: two, d2: one, i: one)
  gain the prefix `PATH="$fast_build:$PATH"`. Assertions stay as they are; if one fails only
  because the build is a stub, follow spec decision 2 and record it in the commit message.

- [ ] **Step 3: Run the suite.**
  Run: `/usr/bin/time -p scripts/tests/test-release-dry-run`
  Expected: `<n> of <n> cases passed`, exit 0; keep the `real` time for the PR.

- [ ] **Step 4: Revert check.** Drop the prefix from d's first `run_release` (`publish`), run the
  suite, see `FAIL publish: a --fast scenario reached a real build` and a non-zero exit; restore.

- [ ] **Step 5: Commit** the script: "Run four release scenarios on the fast build behind a real-build
  guard".

## Final verification (the controller, on the last commit)

- `swift test --package-path Packages/MuninnCore` and `swift test --package-path Packages/MuninnPlatform`:
  record passed/total.
- `/usr/bin/python3 -m unittest discover -s scripts/tests -p 'test_*.py'` and
  `scripts/tests/test-release-dry-run`: pass; the dry-run's wall time against Task 5 Step 0's
  baseline.
- `/usr/bin/python3 scripts/changelog.py check-unreleased`: exit 0.
- The Debug build of Task 3 Step 6.
- `rg 'store\.delete' Muninn` and Task 4's `rg`/`fd` checks: as expected.
