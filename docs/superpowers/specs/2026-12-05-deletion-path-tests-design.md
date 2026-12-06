# Tests for the paths that delete a meeting on their own — design

**Date:** 2026-12-05
**Status:** Implemented — I1 in PR #9; I2 in
[Hulder #9](https://github.com/michaelrigart/hulder/pull/9), I3 in
[Linger #8](https://github.com/michaelrigart/linger/pull/8) and I4 in
[Tafl #5](https://github.com/michaelrigart/tafl/pull/5), each merged to `main`; I5 in
[Skald #4](https://github.com/michaelrigart/skald/pull/4), merged to Skald's v1 branch
`feat/skald-v1`, not to its `main`, which on 2026-12-06 held only docs.
**Sign-off:** Michaël Rigart, 2026-12-05: "go"
**Size:** about 140 lines of non-test code in Muninn, all in increment I1: the probe moved into
MuninnAudio (about 25 added, 12 removed from `AppModel.swift`), `InterruptedRecording` in
MuninnCore (about 45), `recoverInterruptedMeetings` shrunk onto it (about 30 removed, 12 added),
the controller's three discard sites routed through it (about 30), the ended-before-start unreadable
explanation (about 5) and the CHANGELOG entry. Increments I2 to I5 change only test scripts and
plans. The estimate rests on the code it replaces: `AppModel.recoverInterruptedMeetings` and
`probe` (55 lines) and `RecordingController.discard`, `discardPending` and the not-started branch
of `performStop`.
**Canonical for:** the `--fast` scenarios of `scripts/tests/test-release-dry-run` in Muninn,
Hulder, Linger, Tafl and Skald. Their increments reference this document by forge link and path.

## Mandate

- **Goal.** Muninn deletes a meeting on its own in two places, launch recovery and a stop before
  the recording started; both go through one tested function that deletes only when no track
  holds audio, so a regression cannot silently throw away a recording. Along the way Problem copy
  is pinned in one place, the three constant-against-itself smoke tests go, and the release
  dry-run suite does one real signed build instead of seven, in Muninn and its four sibling apps.
- **Done when.**
  1. The probe lives in MuninnAudio as `TrackProbe.probe(_:)`. MuninnAudioTests write with
     `TrackWriter` and assert: a copy taken before `close()` gives `.frames(n)` with n > 0; a
     truncated copy that still holds audio gives `.frames(n)` with n > 0; a header-only file gives
     `.frames(0)`; no file gives `.missing`; bytes that are not a CAF give `.unreadable`. Revert
     check: a probe that always returns `.frames(0)` fails them.
  2. `InterruptedRecording.settle` in MuninnCore is the only code that deletes a meeting without
     the user asking. MuninnCoreTests drive it with a temporary `MeetingStore` and a stub probe and
     assert: every track missing or empty deletes the folder; a track with audio keeps it,
     finished; an unreadable track keeps it, marked unreadable with the explanation for its cause.
     Revert check: deleting on a track with audio fails them. `AppModel.recoverInterruptedMeetings`
     and `RecordingController`'s three not-started sites call it, and `rg 'store\.delete' Muninn`
     finds nothing.
  3. ReachabilityTrackerTests, ProcessingDisplayTests, ActivityTests, PipelineTests, SystemTests and
     ProblemTranslatorTests compare Problem titles and explanations against the factory
     (`Problems.X(...).title`/`.explanation`); `rg -F` over `Packages/*/Tests` for "Ollama isn't
     running on This Mac", "Claude is busy right now" and "The model server on This Mac isn't
     running" finds them only in ProblemTests; `fd SmokeTests.swift Packages` finds nothing.
  4. In Muninn's `scripts/tests/test-release-dry-run`, scenarios c, d, d2 and i are `--fast` and
     each of their eight `run_release` calls runs with a stub `xcodebuild`; a `--fast` scenario
     that reaches a real build fails the suite with a named message (revert check: dropping the
     stub prefix from d's first `run_release` fails the suite); scenario a is the only real signed
     build; the suite passes; the PR records its wall time before and after.
  5. Hulder, Linger, Tafl and Skald carry the same change to their `test-release-dry-run`, each
     suite passing, each in a pull request of its own.
  6. On I1's final commit the MuninnCore and MuninnPlatform suites, the script tests and the Debug
     build pass, and `CHANGELOG.md` has the entry under `## [Unreleased]` → `Changed`.
- **May touch.** Muninn: `Muninn/AppModel.swift`, `Muninn/RecordingController.swift`,
  `Packages/MuninnCore/Sources/MuninnCore/Pipeline/`,
  `Packages/MuninnCore/Sources/MuninnCore/Problems/`, `Packages/MuninnCore/Tests/`,
  `Packages/MuninnPlatform/Sources/MuninnAudio/`, `Packages/MuninnPlatform/Tests/`,
  `scripts/tests/test-release-dry-run`, `CHANGELOG.md`, `docs/superpowers/`. Hulder, Linger, Tafl
  and Skald: `scripts/tests/test-release-dry-run` and `docs/superpowers/plans/` only. Not touched:
  `scripts/release` in any repository, CI workflows, `project.yml`, and any shipped behaviour other
  than the stop decision and its message.
- **Increments.** See Increments: I1 in Muninn, I2 to I5 one per sibling.
- **Dependencies.** none
- **Pre-authorised actions.** none
- **Decisions I expect to make without you.**
  1. A `TrackWriter` file that holds audio probes as `.frames(0)` after all (a write pattern the
     experiment below missed): fix the probe so it never does, with the failing case as its test.
  2. One of scenarios c, d, d2 or i asserts something only a real build gives: move that assertion
     to scenario a, or leave that one scenario on the real build, whichever keeps the assertion.
  3. The signing identity is not usable when the suite runs: the full `test-release-dry-run` run
     becomes a check by hand in the pull request, with its exact command, and everything else
     finishes.
  4. A sibling's suite differs around these scenarios: make the same change in its terms and
     record the difference in that increment's plan and pull request.
  5. A sibling's increment cannot be started or its pull request cannot be opened: Muninn's pull
     request records why and the command that would open it.
  6. A Problem assertion in the six suites is about the copy itself rather than about the mapping:
     it moves to ProblemTests, never left as a second literal.

## Why

A test audit of 2026-11-28 found that the app target, which has no test target, holds two paths
that delete a meeting folder without the user asking:

- `AppModel.recoverInterruptedMeetings` probes each track of a meeting left `.recording` by a crash
  and deletes the meeting when every existing track opens with length 0. The probe,
  `AppModel.probe(_:)`, had no test: nothing showed what `AVAudioFile` reports for a CAF that
  `TrackWriter` never closed. If it reported 0, a crash would cost the user the recording.
- `RecordingController` discards the meeting when a stop arrives before the recording started
  (`didStart` false), and in two related places: a process tap that failed after the call ended,
  and a pending meeting dropped after a failed process tap. None has a test; the deletion is
  guarded only by the order in which `didStart` is set.

The same audit found Problem titles repeated as literals across seven test files, three smoke tests
that compare a constant with itself, and a release dry-run suite that runs real signed builds in
scenarios that test only git, pull request and asset handling.

## What the experiment showed

CAFs written the way `TrackWriter` writes them (16-bit integer PCM, Float32 processing format),
copied before `close()`, open with exactly the frames already on disk: writes of 1, 10, 480,
5 × 480, 9 × 480, 3 × 1,024, 4,095, 4,096 and 100 × 512 frames came back exact, mono and stereo.
The CAF data chunk is written with an unknown size and read to the end of the file. A single write
of more than 4,096 frames holds the remainder back until the next write. A truncated copy reports
what is left; one truncated into the 4,096-byte header holds no audio and reports 0. So today's
probe is correct, and I1 adds the regression test and the move rather than a fix.

## Design

### 1. The probe in MuninnAudio

`extension TrackProbe { public static func probe(_ url: URL) -> TrackProbe }` in a new file next to
`TrackWriter`, with the body of today's `AppModel.probe(_:)`: `.missing` when no file exists,
`.frames(AVAudioFile(forReading:).length)` when it opens, `.unreadable` (logged with the file's
name, subsystem `AppIdentity.bundleIdentifier`) when it does not. `AppModel.probe(_:)` goes.

Tests in MuninnAudioTests, beside the `TrackWriter` tests: write a sine with `TrackWriter`, copy the
file before `close()` (what a kill leaves), then close; truncate a copy by part of its data; plus a
header-only file, a missing file and a file of non-CAF bytes.

### 2. One function for every deletion Muninn makes on its own

`InterruptedRecording.settle(_ id: MeetingID, in store: MeetingStore, cause: Cause, probe: (URL) ->
TrackProbe) throws -> Settled` in `Pipeline/`, next to `LaunchRecovery`:

- It probes `store.audioURL(id, track:)` for `.mic` and `.system`, the one place that lists the
  tracks, and asks `LaunchRecovery.decide`.
- `.delete`: `store.delete(id)`, returns `.deleted`.
- `.transcribe`: `MeetingActions.finishRecording` with `endedAt` the newest modification date of
  the tracks that exist (never before `startedAt`; now when none has a date), saved through
  `store.update`, returns `.finished(Meeting)`.
- `.markUnreadable`: status `.failed(Problems.recordingUnreadable(cause, …))` and the same
  `endedAt`, returns `.unreadable(Meeting)`.
- `Cause` is `.quit` (launch recovery) or `.endedBeforeStart` (the controller's three sites). It
  picks the unreadable explanation: `.quit` keeps today's "Muninn quit while recording, and the
  audio files can't be opened."; `.endedBeforeStart` reads "The recording ended before it had
  started, and the audio files can't be opened."
- A store failure is thrown as `InterruptedRecording.Failure`, which carries the decision it was
  carrying out and the store's error, so a caller can tell a failed delete from a failed save. It
  records no Activity entry.

`LaunchRecovery.decide` and its table tests stay. `AppModel` wraps `settle` with
`TrackProbe.probe` and applies the returned meeting to its list, or removes the deleted one, and
lets the error through. Each caller keeps what is its own today:

- `recoverInterruptedMeetings` passes `.quit`, records today's Activity entries ("Removed an empty
  interrupted recording", "Recovered an interrupted recording"), collects the finished ids and
  logs an error, as today.
- `RecordingController` passes `.endedBeforeStart` at its three not-started sites: the not-started
  branch of `performStop` (files closed by the `session.stop()` it has already awaited), the
  process-tap failure after the call ended, and `discardPending` (both with files closed by
  `RecordingSession.abortStart()` before `start()` threw). It records no Activity entry for a
  deletion, as `discard` does not today; a kept meeting is recorded and processed as a stopped
  recording is. A failed delete becomes today's `.deletingMeeting` notice; a failed save becomes
  the notice the started branch posts today (`ProblemContext(stage: .recording, subject: "the end
  of the recording")`), never a delete message. Both notices are translated from the store's
  error that `Failure` carries, not from `Failure` itself, so the disk-write wording still
  applies.

Started recordings never go through `settle`.

Visible change: a stop pressed while `session.start()` is still running, after it has written some
audio, now keeps that short meeting and transcribes it instead of deleting it. CHANGELOG, under
`Changed`: a recording stopped while it was still starting is kept when it already holds audio.

Tests: `InterruptedRecording` in MuninnCoreTests with a temporary `MeetingStore`, as StorageTests
and PipelineTests build one, and a stub probe: all missing, all empty, empty and missing → folder
gone; one track with audio → folder kept, status finished, `endedAt` from the file; one unreadable
(alone, and beside a track with audio) → folder kept, failed with the cause's explanation; a track
with audio for a meeting whose `meeting.json` is missing → throws a `Failure` whose decision is
`.transcribe`, folder kept (revert check: rethrowing the store's error unwrapped fails it). A
ProblemTests row covers the new explanation. The controller and `AppModel` wrappers are glue
without a test target; their check is the Debug build, the `rg` in done-when 2 and the review. The
race window is under a second and is not a manual test.

### 3. Problem copy in one place

In the six suites, each literal Problem title or explanation becomes the factory call the code
under test uses (`Problems.thisMacServerNotRunning(api:claudeKeyPresent:waiting:).title`,
`Problems.claudeBusy().title`, and so on). ProblemTests and `catalogueFollowsTheCopyRules` keep the
literal copy that is there today; "Claude is busy right now" has no literal in ProblemTests and
after this change is pinned by no test, which is intended: the mapping is what the other suites
test. The `actions ==` checks stay. `SmokeTests.swift` goes from MuninnCoreTests, MuninnAudioTests
and MuninnSpeechTests; each target keeps other tests.

### 4. The release dry-run suite

Today seven `run_release` calls build for real: scenario a, c3 and its rerun, d and its resume, d2
and i. Scenarios c (`resume`), d (`publish`), d2 (`incomplete`) and i (`oldrelease`) call
`new_scenario … --fast`, and all eight of their `run_release` calls run with
`PATH="$fast_build:$PATH"`, as about twenty scenarios already do. A `--fast` `new_scenario` puts a
guard folder at the front of the suite's base `PATH`, and a scenario without `--fast` restores the
base `PATH`. The guard's `xcodebuild` answers `-version`, so the release script's Xcode check
still passes, and on anything else prints that a `--fast` scenario reached a real build and exits
1, so a missing prefix cannot leave a real build in place. A call's own stub prefix
(`$fast_build`, `$failing_build`, `$failing_xcodebuild`) is prepended later and wins; the `--fast`
calls that stop before the build step (`branch-exists`, `pushfail`, `create-fails`,
`merge-fails`, `view-*`, `commit-fails`, `commit-edits`) need no change. Scenario a stays the one
real signed Release build and `brew style` run.
The four scenarios' assertions are about tags, pull requests, assets, checksums and the cask; none
reads the built app's signature. `scripts/release` is not changed. The PR records the suite's wall
time on `main` and on the branch.

### 5. The ports

Hulder, Linger, Tafl and Skald each take the same change on a branch `test/release-dry-run-fast`,
with a plan in their own `docs/superpowers/plans/` that names this spec as canonical by forge link
and path and lists only their differences. Each opens its own pull request; Muninn's merges first.

## Increments

- **I1 — Muninn** (about 140 lines of non-test code): sections 1 to 4. It merges alone because
  every change is local to Muninn and the suites pass on it.
- **I2 — Hulder**, **I3 — Linger**, **I4 — Tafl**, **I5 — Skald** (0 lines of non-test code each;
  about 20 lines of test script and a plan): section 5. Each merges alone because it changes only
  its own repository's test script. Each starts once I1's dry-run suite passes on I1's branch.

## Non-goals

- The audit's other findings: the duplicate Obsidian test, the Problem tests added per review
  finding, pinned default model names, an in-memory Keychain backend, duplicated action lists and
  the wall-clock tests.
- A test target for the app.
- Any change to `scripts/release` or to CI.

## Acceptance

Done when the Mandate's six items hold, checked by: the MuninnAudio and MuninnCore tests named
above with their revert checks; the `rg` and `fd` checks in done-when 2 and 3; the suite's own
`--fast` guard and its revert check; `scripts/tests/test-release-dry-run` passing in each of the
five repositories, with its timings in Muninn's PR; and the Core, Platform, script and Debug build
runs on I1's final commit.

## Decisions made without you

1. **Who reviewed this spec.** The usual cross-model spec review was unavailable on 2026-12-05,
   so an independent model review stood in. It reviewed the spec cold in four rounds and
   approved; its last two minor findings (a test for `Failure`, and translating the store's error
   rather than the wrapper) are folded in above.
   Reverse by running the cross-model review on this spec once it is available.
2. **Who reviewed I1's plan.** The cross-model plan review was unavailable as well, so
   the same kind of independent model review stood in. It asked for seven changes in its first
   round (which Problem assertions stay in their suites, a changelog check that reads the file, a
   signed Debug build, the ending-time test across two tracks, among others) and approved the
   second. Reverse by running the cross-model review on the plan once it is available.
