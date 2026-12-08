import Foundation
import Testing
@testable import MuninnCore

struct ProcessingDisplayTests {
    private let a = MeetingID(rawValue: "a")
    private let b = MeetingID(rawValue: "b")
    private let c = MeetingID(rawValue: "c")
    private let t = Date(timeIntervalSince1970: 1_800_000_000)

    private func meeting(_ id: MeetingID, _ status: ProcessingStatus, title: String = "Sync", engineNotice: Problem? = nil) -> Meeting {
        Meeting(
            id: id, title: title, startedAt: t, endedAt: t.addingTimeInterval(600),
            captureMode: .micOnly, language: "en", accountID: nil, association: nil, client: nil, candidateEvents: [],
            attendees: [], recipients: [], flags: [], speakerNames: [:], status: status, summaryEngine: nil,
            engineNotice: engineNotice, exportedNotePath: nil, metrics: ProcessingMetrics()
        )
    }

    private func work(_ id: MeetingID, _ stage: PipelineStage, engine: EngineKind? = nil) -> PipelineWork {
        PipelineWork(meetingID: id, stage: stage, engine: engine, stageStartedAt: t)
    }

    private func progress(_ meeting: Meeting, _ snapshot: PipelineSnapshot, speechModel: SpeechModelPreparation? = nil) -> MeetingProgress {
        ProcessingDisplay.progress(for: meeting, snapshot: snapshot, speechModel: speechModel)
    }

    private var busy: PipelineSnapshot {
        PipelineSnapshot(current: work(a, .transcribing), queued: [b, c])
    }

    @Test func queuedMeetingShowsItsPosition() {
        #expect(progress(meeting(c, .transcribing), busy) == .queued(ahead: 2))
        #expect(progress(meeting(b, .ready), busy) == .queued(ahead: 1))
    }

    @Test func retriedFailureShowsAsQueued() {
        let problem = Problems.claudeBusy()
        #expect(progress(meeting(c, .failed(problem)), busy) == .queued(ahead: 2))
        #expect(progress(meeting(MeetingID(rawValue: "d"), .failed(problem)), busy) == .failed(problem))
    }

    @Test func aRetriedFailureWaitingItsTurnDoesNotNeedAttention() {
        let failed = meeting(c, .failed(Problems.claudeBusy()))
        #expect(failed.needsAttention)
        #expect(!ProcessingDisplay.needsAttention(failed, snapshot: busy))
        let running = meeting(a, .failed(Problems.claudeBusy()))
        #expect(!ProcessingDisplay.needsAttention(running, snapshot: busy))
        let idle = meeting(MeetingID(rawValue: "d"), .failed(Problems.claudeBusy()))
        #expect(ProcessingDisplay.needsAttention(idle, snapshot: busy))
        #expect(!ProcessingDisplay.needsAttention(meeting(MeetingID(rawValue: "d"), .ready), snapshot: busy))
    }

    @Test func waitWinsOverQueue() {
        #expect(progress(meeting(c, .waiting(.thisMacUnreachable)), busy) == .waiting(.thisMacUnreachable))
    }

    @Test func aClearedWaitShowsItsQueuePosition() {
        #expect(progress(meeting(c, .waiting(.queued)), busy) == .queued(ahead: 2))
        let other = meeting(MeetingID(rawValue: "d"), .waiting(.queued))
        #expect(progress(other, busy) == .queued(ahead: 3))
    }

    @Test func currentWorkShowsTheStage() {
        let current = work(a, .writingRecap, engine: .claude)
        let snapshot = PipelineSnapshot(current: current, queued: [])
        #expect(progress(meeting(a, .summarizing), snapshot) == .working(current))
    }

    @Test func speechModelPreparationShowsWhileTranscribing() {
        let preparation = SpeechModelPreparation(model: "Parakeet v3", fraction: 0.4)
        #expect(progress(meeting(a, .transcribing), busy, speechModel: preparation) == .preparingSpeechModel(preparation))
        let writing = PipelineSnapshot(current: work(a, .writingRecap), queued: [])
        #expect(progress(meeting(a, .summarizing), writing, speechModel: preparation) == .working(work(a, .writingRecap)))
    }

    @Test func processingStatusOutsideTheQueueReadsAsWaitingItsTurn() {
        for status in [ProcessingStatus.transcribing, .diarizing, .cleaning, .summarizing] {
            #expect(progress(meeting(a, status), .idle) == .queued(ahead: 0))
        }
    }

    @Test func queuePositionCountsNothingAheadWhenNothingRuns() {
        let snapshot = PipelineSnapshot(current: nil, queued: [b, c])
        #expect(progress(meeting(c, .ready), snapshot) == .queued(ahead: 1))
    }

    @Test func currentWorkBeatsAWaitThatHasNotBeenRewritten() {
        let current = work(a, .transcribing)
        let snapshot = PipelineSnapshot(current: current, queued: [])
        #expect(progress(meeting(a, .waiting(.thisMacUnreachable)), snapshot) == .working(current))
    }

    @Test func readyAndRecordingShowNothing() {
        #expect(progress(meeting(a, .ready), .idle) == .none)
        #expect(progress(meeting(a, .recording), .idle) == .none)
    }

    @Test func menuLines() {
        let snapshot = PipelineSnapshot(current: work(a, .writingRecap), queued: [])
        #expect(ProcessingDisplay.workLine(meetings: [meeting(a, .summarizing, title: "Supplier call")], snapshot: snapshot) == "Writing the recap · Supplier call · step 4 of 4")
        #expect(ProcessingDisplay.workLine(meetings: [], snapshot: snapshot) == nil)
        #expect(ProcessingDisplay.workLine(meetings: [meeting(a, .ready)], snapshot: .idle) == nil)
        #expect(ProcessingDisplay.attentionLine(count: 0) == nil)
        #expect(ProcessingDisplay.attentionLine(count: 1) == "1 meeting needs attention")
        #expect(ProcessingDisplay.attentionLine(count: 3) == "3 meetings need attention")
    }

    @Test func theWorkLineCutsALongTitle() {
        let title = "Quarterly planning with the supplier and the finance team about the new contract"
        let snapshot = PipelineSnapshot(current: work(a, .writingRecap), queued: [])
        let line = ProcessingDisplay.workLine(meetings: [meeting(a, .summarizing, title: title)], snapshot: snapshot)
        #expect(line?.contains(MenuText.oneLine(title, limit: 32)) == true)
        #expect(line?.contains(title) == false)
        #expect(line?.hasSuffix("step 4 of 4") == true)
    }

    @Test func attentionReasonNamesTheCause() {
        #expect(ProcessingDisplay.attentionReason(meeting(a, .waiting(.thisMacUnreachable)), api: .ollama) == Problems.thisMacServerNotRunning(api: .ollama, claudeKeyPresent: false, waiting: true).title)
        #expect(ProcessingDisplay.attentionReason(meeting(a, .failed(Problems.claudeBusy())), api: .ollama) == Problems.claudeBusy().title)
        #expect(ProcessingDisplay.attentionReason(meeting(a, .ready, engineNotice: Problems.claudeKeyMissing()), api: .ollama) == Problems.claudeKeyMissing().title)
        #expect(ProcessingDisplay.attentionReason(meeting(a, .ready), api: .ollama) == nil)
        #expect(ProcessingDisplay.attentionReason(meeting(a, .waiting(.studioUnreachable)), api: .ollama) == nil)
        #expect(ProcessingDisplay.attentionReason(meeting(a, .waiting(.queued)), api: .ollama) == nil)
        let warning = Problems.writtenOnThisMac(because: .studioUnreachable)
        #expect(ProcessingDisplay.attentionReason(meeting(a, .ready, engineNotice: warning), api: .ollama) == nil)
    }

    // MARK: Attention tracker

    private var failed: ProcessingStatus { .failed(Problems.claudeBusy()) }

    @Test func meetingsAlreadyNeedingAttentionAtLaunchAreNotAnnounced() {
        var tracker = AttentionTracker(seed: [meeting(a, failed)])
        #expect(tracker.update([meeting(a, failed)], isRecording: false).isEmpty)
    }

    @Test func enteringAttentionAnnouncesOnce() {
        var tracker = AttentionTracker(seed: [meeting(a, .ready)])
        #expect(tracker.update([meeting(a, failed)], isRecording: false) == [a])
        #expect(tracker.update([meeting(a, failed)], isRecording: false).isEmpty)
        #expect(tracker.update([meeting(a, .ready)], isRecording: false).isEmpty)
        #expect(tracker.update([meeting(a, failed)], isRecording: false) == [a])
    }

    @Test func aWaitRewrittenEvery15SecondsIsNotRepeated() {
        var tracker = AttentionTracker(seed: [meeting(a, .summarizing)])
        let waiting = [meeting(a, .waiting(.thisMacUnreachable))]
        #expect(tracker.update(waiting, isRecording: false) == [a])
        for _ in 0..<4 {
            #expect(tracker.update(waiting, isRecording: false).isEmpty)
        }
    }

    @Test func aMeetingTrashedAndPutBackStillNeedingAttentionIsNotAnnouncedAgain() {
        var tracker = AttentionTracker(seed: [meeting(a, failed)])
        #expect(tracker.update([], isRecording: false).isEmpty)
        #expect(tracker.update([meeting(a, failed)], isRecording: false).isEmpty)
    }

    @Test func announcementsWaitForTheRecordingToStop() {
        var tracker = AttentionTracker(seed: [meeting(a, .ready)])
        #expect(tracker.update([meeting(a, failed)], isRecording: true).isEmpty)
        #expect(tracker.update([meeting(a, failed)], isRecording: true).isEmpty)
        #expect(tracker.update([meeting(a, failed)], isRecording: false) == [a])
    }

    @Test func aMeetingThatRecoversDuringTheRecordingIsNotAnnounced() {
        var tracker = AttentionTracker(seed: [meeting(a, .ready)])
        #expect(tracker.update([meeting(a, failed)], isRecording: true).isEmpty)
        #expect(tracker.update([meeting(a, .ready)], isRecording: true).isEmpty)
        #expect(tracker.update([meeting(a, .ready)], isRecording: false).isEmpty)
    }
}
