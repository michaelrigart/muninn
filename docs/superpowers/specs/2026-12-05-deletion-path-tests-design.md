# Tests for the paths that delete a meeting on their own — design

**Date:** 2026-12-05
**Status:** In progress — PR #9
**Sign-off:** pending
**Size:** about 110 lines of non-test code in Muninn, all in increment I1: the probe moved into
MuninnAudio (about 25 added, 12 removed from `AppModel.swift`), `RecordingStop` in MuninnCore
(about 15), the controller's three discard sites routed through one helper (about 45), and the
CHANGELOG entry. Increments I2 to I5 change only test scripts and plans. The estimate rests on the
current `AppModel.recoverInterruptedMeetings`/`probe` (55 lines) and
`RecordingController.discard`/`discardPending`/`performStop` (the code it replaces).
**Canonical for:** the `--fast` scenarios of `scripts/tests/test-release-dry-run` in Muninn,
Hulder, Linger, Tafl and Skald. Their increments reference this document by forge link and path.

## Mandate

- **Goal.** Muninn deletes a meeting on its own in two places, launch recovery and a stop before
  the recording started; both run under tests and follow one rule, so a regression cannot silently
  throw away a recording. Along the way Problem copy is pinned in one place, the three
  constant-against-itself smoke tests go, and the release dry-run suite does one real signed build
  instead of five, in Muninn and its four sibling apps.
- **Done when.**
  1. The probe lives in MuninnAudio as `TrackProbe.probe(_:)` and `AppModel` calls it.
     MuninnAudioTests write with `TrackWriter` and assert: a copy taken before `close()` gives
     `.frames(n)` with n > 0; a truncated copy that still holds audio gives `.frames(n)` with
     n > 0; a header-only file gives `.frames(0)`; no file gives `.missing`; bytes that are not a
     CAF give `.unreadable`. Revert check: a probe that always returns `.frames(0)` fails them.
  2. `RecordingStop.decide(started:tracks:)` in MuninnCore decides keep or discard at stop and has
     tests; `RecordingController` calls it at all three of its discard sites and deletes only on
     its `.delete`.
  3. ReachabilityTrackerTests, ProcessingDisplayTests, ActivityTests, PipelineTests, SystemTests and
     ProblemTranslatorTests compare Problem titles and explanations against the factory
     (`Problems.X(...).title`/`.explanation`); `rg "Ollama isn't running on This Mac"
     Packages/*/Tests` finds only ProblemTests; the three `SmokeTests.swift` files are gone.
  4. In Muninn's `scripts/tests/test-release-dry-run`, scenarios c, d, d2 and i run with `--fast`
     and `$fast_build`; scenario a is the only real signed build; the suite passes; the PR records
     its wall time before and after.
  5. Hulder, Linger, Tafl and Skald carry the same change to their `test-release-dry-run`, each
     suite passing, each in a pull request of its own.
  6. On I1's final commit the MuninnCore and MuninnPlatform suites, the script tests and the Debug
     build pass, and `CHANGELOG.md` has the entry under `## [Unreleased]` → `Changed`.
- **May touch.** Muninn: `Muninn/AppModel.swift`, `Muninn/RecordingController.swift`,
  `Packages/MuninnCore/Sources/MuninnCore/Pipeline/`, `Packages/MuninnCore/Tests/`,
  `Packages/MuninnPlatform/Sources/MuninnAudio/`, `Packages/MuninnPlatform/Tests/`,
  `scripts/tests/test-release-dry-run`, `CHANGELOG.md`, `docs/superpowers/`. Hulder, Linger, Tafl
  and Skald: `scripts/tests/test-release-dry-run` and `docs/superpowers/plans/` only. Not touched:
  `scripts/release` in any repository, CI workflows, `project.yml`, and any shipped behaviour other
  than the stop decision.
- **Increments.** See Increments: I1 in Muninn, I2 to I5 one per sibling.
- **Dependencies.** none
- **Pre-authorised actions.** none
- **Decisions I expect to make without you.**
  1. A `TrackWriter` file that holds audio probes as `.frames(0)` after all (a write pattern the
     experiment below missed): fix the probe so it never does, with the failing case as its test.
  2. One of scenarios c, d, d2 or i asserts something only a real build gives: move that assertion
     to scenario a, or leave that one scenario on the real build, whichever keeps the assertion.
  3. The signing identity is not usable from the suite's run (no identity, or a keychain prompt
     that needs a person): park the full `test-release-dry-run` run, with its exact command, as a
     check by hand in the PR, and finish everything else.
  4. A sibling's suite differs around these scenarios: make the same change in its terms and
     record the difference in that increment's plan and PR.
  5. Opening a sibling increment fails: record it and go on without it; the final report gives the
     command that opens it.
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
that compare a constant with itself, and a release dry-run suite that runs five real signed builds.

## What the experiment showed

CAFs written the way `TrackWriter` writes them (16-bit integer PCM, Float32 processing format),
copied before `close()`, open with exactly the frames already on disk: writes of 1, 10, 480,
5 × 480, 9 × 480, 3 × 1,024, 4,095, 4,096 and 100 × 512 frames came back exact, mono and stereo. The CAF data chunk
is written with an unknown size and read to the end of the file. A single write of more than 4,096
frames holds the remainder back until the next write. A truncated copy reports what is left; one
truncated into the 4,096-byte header holds no audio and reports 0. So today's probe is correct, and
I1 adds the regression test and the move rather than a fix.

## Design

### 1. The probe in MuninnAudio

`extension TrackProbe { public static func probe(_ url: URL) -> TrackProbe }` in a new file next to
`TrackWriter`, with the body of today's `AppModel.probe(_:)`: `.missing` when no file exists,
`.frames(AVAudioFile(forReading:).length)` when it opens, `.unreadable` (logged with the file's
name, subsystem `AppIdentity.bundleIdentifier`) when it does not. `AppModel` gains
`trackProbes(_ id: MeetingID) -> [TrackProbe]` over `Track.mic` and `Track.system`, used by launch
recovery and by the controller, so the list of tracks probed lives in one place. `LaunchRecovery`
and its table tests stay as they are.

Tests in MuninnAudioTests, beside the `TrackWriter` tests: write a sine with `TrackWriter`, copy the
file before `close()` (what a kill leaves), then close; truncate a copy by part of its data; plus a
header-only file, a missing file and a file of non-CAF bytes.

### 2. One rule for a stop before the start

`RecordingStop.decide(started: Bool, tracks: [TrackProbe]) -> RecoveryAction` in
`Pipeline/`, next to `LaunchRecovery`: a started recording is `.transcribe`, whatever its tracks;
one that never started follows `LaunchRecovery.decide(tracks)`, so it is deleted only when every
existing track opens empty, transcribed when any track holds audio, and kept, marked unreadable,
when a track cannot be opened.

`RecordingController` routes its three discard sites (the not-started branch of `performStop`, the
process-tap failure after the call ended, and `discardPending`) through one helper that probes the
tracks with `model.trackProbes`, asks `RecordingStop.decide`, and then deletes, finishes and
processes the meeting, or marks it failed with `Problems.recordingUnreadable`, the same three
outcomes launch recovery has. The probe runs after `session.stop()` has closed the files.

Visible change: a stop pressed while `session.start()` is still running, after it has written some
audio, now keeps that short meeting and transcribes it instead of deleting it. CHANGELOG, under
`Changed`: a recording stopped while it was still starting is kept when it already holds audio.

Tests: `RecordingStop` cases beside `LaunchRecoveryTests` (started with empty, missing and audio
tracks; not started with all missing, all empty, one with audio, one unreadable). The controller is
glue without a test target; its check is the Debug build and the review. The race window is under
a second and is not a manual test.

### 3. Problem copy in one place

In the six suites, each literal Problem title or explanation becomes the factory call the code
under test uses (`Problems.thisMacServerNotRunning(api:claudeKeyPresent:waiting:).title`,
`Problems.claudeBusy().title`, and so on). ProblemTests and `catalogueFollowsTheCopyRules` keep the
literal copy. The `actions ==` checks stay. `SmokeTests.swift` goes from MuninnCoreTests,
MuninnAudioTests and MuninnSpeechTests; each target keeps other tests.

### 4. The release dry-run suite

Scenarios c (`resume`), d (`publish`), d2 (`incomplete`) and i (`oldrelease`) call
`new_scenario … --fast` and run `scripts/release` with `PATH="$fast_build:$PATH"`, as about twenty
scenarios already do. Scenario a stays the one real signed Release build and `brew style` run. Their
assertions are about tags, pull requests, assets, checksums and the cask; none reads the built
app's signature. `scripts/release` is not changed. The PR records the suite's wall time on `main`
and on the branch.

### 5. The ports

Hulder, Linger, Tafl and Skald each take the same change on a branch `test/release-dry-run-fast`,
with a plan in their own `docs/superpowers/plans/` that names this spec as canonical by forge link
and path and lists only their differences. Each opens its own pull request; Muninn's merges first.

## Increments

- **I1 — Muninn** (about 110 lines of non-test code): sections 1 to 4. It merges alone because
  every change is local to Muninn and the suites pass on it.
- **I2 — Hulder**, **I3 — Linger**, **I4 — Tafl**, **I5 — Skald** (0 lines of non-test code each;
  about 10 lines of test script and a plan): section 5. Each merges alone because it changes only
  its own repository's test script. Each starts once I1's dry-run suite passes on I1's branch.

## Non-goals

- The audit's other findings: the duplicate Obsidian test, the Problem tests added per review
  finding, pinned default model names, an in-memory Keychain backend, duplicated action lists and
  the wall-clock tests.
- A test target for the app.
- Any change to `scripts/release` or to CI.

## Acceptance

Done when the Mandate's six items hold, checked by: the MuninnAudio and MuninnCore tests named
above with their revert checks; `rg` over the test folders; `fd SmokeTests.swift Packages` empty;
`scripts/tests/test-release-dry-run` passing in each of the five repositories, with its timings in
Muninn's PR; and the Core, Platform, script and Debug build runs on I1's final commit.
