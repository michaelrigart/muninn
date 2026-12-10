import Foundation
import Testing
@testable import MuninnCore

struct InterruptedRecordingTests {
    private let startedAt = Date(timeIntervalSince1970: 1_792_000_000)
    private let id = MeetingID(rawValue: "2026-10-22-1400-acme")

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("muninn-interrupted-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func meeting(_ id: MeetingID) -> Meeting {
        Meeting(
            id: id, title: "Acme sync", startedAt: startedAt, endedAt: nil,
            captureMode: .call(appBundleID: "us.zoom.xos"), language: "en", accountID: "work",
            association: nil, client: "Acme", candidateEvents: [], attendees: [Attendee(name: "Ada", email: "ada@acme.test")],
            recipients: [], flags: [Flag(offset: 5)], speakerNames: ["S1": "Ada"], status: .recording,
            summaryEngine: .macbook, engineNotice: nil, exportedNotePath: nil, metrics: ProcessingMetrics()
        )
    }

    /// Creates the meeting and writes a file for every track in `modified`, dated as given.
    private func record(_ store: MeetingStore, modified: [Track: Date] = [:]) throws {
        try store.create(meeting(id))
        for (track, date) in modified {
            let url = store.audioURL(id, track: track)
            try Data("audio".utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
    }

    private func settle(_ store: MeetingStore, cause: InterruptedRecording.Cause = .quit, mic: TrackProbe, system: TrackProbe) throws -> InterruptedRecording.Settled {
        try InterruptedRecording.settle(id, in: store, cause: cause) { url in
            url == store.audioURL(id, track: .mic) ? mic : system
        }
    }

    @Test func deletesWhenEveryTrackIsMissing() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MeetingStore(root: root)
        try record(store)
        #expect(try settle(store, mic: .missing, system: .missing) == .deleted)
        #expect(!store.exists(id))
    }

    @Test func deletesWhenEveryTrackIsEmpty() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MeetingStore(root: root)
        try record(store, modified: [.mic: startedAt + 5, .system: startedAt + 5])
        #expect(try settle(store, mic: .frames(0), system: .frames(0)) == .deleted)
        #expect(!store.exists(id))
    }

    @Test func deletesWhenOneTrackIsEmptyAndOneIsMissing() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MeetingStore(root: root)
        try record(store, modified: [.mic: startedAt + 5])
        #expect(try settle(store, mic: .frames(0), system: .missing) == .deleted)
        #expect(!store.exists(id))
    }

    @Test func deletesWithoutErrorWhenTheFolderIsAlreadyGone() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MeetingStore(root: root)
        #expect(try settle(store, mic: .missing, system: .missing) == .deleted)
        #expect(!store.exists(id))
    }

    @Test func keepsAndFinishesAMeetingWithAudio() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MeetingStore(root: root)
        try record(store, modified: [.mic: startedAt + 30, .system: startedAt + 60])
        let settled = try settle(store, mic: .frames(0), system: .frames(4_800))
        guard case .finished(let finished) = settled else {
            Issue.record("expected .finished, got \(settled)")
            return
        }
        #expect(finished.status == .transcribing)
        #expect(finished.endedAt == startedAt + 60)
        #expect(store.exists(id))
        #expect(try store.load(id) == finished)
    }

    @Test func neverEndsBeforeTheMeetingStarted() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MeetingStore(root: root)
        try record(store, modified: [.mic: startedAt - 60])
        let settled = try settle(store, mic: .frames(4_800), system: .missing)
        guard case .finished(let finished) = settled else {
            Issue.record("expected .finished, got \(settled)")
            return
        }
        #expect(finished.endedAt == startedAt)
    }

    @Test func keepsAnUnreadableTrackAndExplainsTheQuit() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MeetingStore(root: root)
        try record(store, modified: [.mic: startedAt + 10])
        let settled = try settle(store, cause: .quit, mic: .unreadable, system: .missing)
        guard case .unreadable(let kept) = settled else {
            Issue.record("expected .unreadable, got \(settled)")
            return
        }
        #expect(kept.status == .failed(Problems.recordingUnreadable(.quit, details: ProblemDetails(stage: .recording))))
        #expect(kept.endedAt == startedAt + 10)
        #expect(try store.load(id) == kept)
    }

    @Test func keepsAnUnreadableTrackBesideAudioAndExplainsTheEarlyEnd() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MeetingStore(root: root)
        try record(store, modified: [.mic: startedAt + 10, .system: startedAt + 20])
        let settled = try settle(store, cause: .endedBeforeStart, mic: .frames(4_800), system: .unreadable)
        guard case .unreadable(let kept) = settled else {
            Issue.record("expected .unreadable, got \(settled)")
            return
        }
        #expect(kept.status == .failed(Problems.recordingUnreadable(.endedBeforeStart, details: ProblemDetails(stage: .recording))))
        #expect(kept.endedAt == startedAt + 20)
        #expect(try store.load(id) == kept)
    }

    @Test func throwsTheDecisionWhenTheMeetingFileIsMissing() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MeetingStore(root: root)
        try FileManager.default.createDirectory(at: store.directory(id).appendingPathComponent("audio", isDirectory: true), withIntermediateDirectories: true)
        try Data("audio".utf8).write(to: store.audioURL(id, track: .mic))
        let failure = #expect(throws: InterruptedRecording.Failure.self) {
            try settle(store, mic: .frames(4_800), system: .missing)
        }
        #expect(failure?.decision == .transcribe)
        let stored = #expect(throws: CocoaError.self) { try store.load(id) }
        #expect(stored?.code == .fileReadNoSuchFile)
        #expect((failure?.error as? CocoaError) == stored)
        #expect(store.exists(id))
    }
}
