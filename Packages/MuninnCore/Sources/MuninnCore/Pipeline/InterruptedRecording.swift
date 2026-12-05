import Foundation

/// Settles a meeting left `.recording` with no live recorder: after a crash, or a stop that arrived before the recording started.
///
/// This is the only code that deletes a meeting without the user asking, and it does so only when no existing track holds audio.
/// A meeting with audio is kept and finished; one with an unreadable track is kept and marked failed.
public enum InterruptedRecording {
    /// Why the recording has no live recorder; it picks the explanation shown for an unreadable track.
    public enum Cause: Equatable, Sendable { case quit, endedBeforeStart }

    public enum Settled: Equatable, Sendable {
        case deleted
        case finished(Meeting)
        case unreadable(Meeting)
    }

    /// A store error, with the decision that was being carried out when it happened.
    public struct Failure: Error {
        public let decision: RecoveryAction
        public let error: any Error
    }

    /// A meeting that is kept is closed at its newest audio file's modification date, never before it started.
    public static func settle(_ id: MeetingID, in store: MeetingStore, cause: Cause,
                              probe: (URL) -> TrackProbe) throws(Failure) -> Settled {
        let urls = [Track.mic, Track.system].map { store.audioURL(id, track: $0) }
        let probes = urls.map(probe)
        let decision = LaunchRecovery.decide(probes)
        let newest = zip(urls, probes).filter { $0.1 != .missing }.compactMap {
            (try? FileManager.default.attributesOfItem(atPath: $0.0.path))?[.modificationDate] as? Date
        }.max() ?? Date()
        do {
            switch decision {
            case .delete:
                try store.delete(id)
                return .deleted
            case .transcribe:
                return .finished(try store.update(id) { $0 = MeetingActions.finishRecording($0, endedAt: max(newest, $0.startedAt)) })
            case .markUnreadable:
                return .unreadable(try store.update(id) {
                    $0.status = .failed(Problems.recordingUnreadable(cause, details: ProblemDetails(stage: .recording)))
                    $0.endedAt = max(newest, $0.startedAt)
                })
            }
        } catch {
            throw Failure(decision: decision, error: error)
        }
    }
}
