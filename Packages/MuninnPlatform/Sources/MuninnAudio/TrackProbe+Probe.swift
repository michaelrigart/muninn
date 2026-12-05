import AVFoundation
import MuninnCore
import os

extension TrackProbe {
    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "recording")

    /// Opens a track the way the readers do: a header-only file is what a crash right after start leaves, and a file
    /// that won't open is reported as such rather than counted as empty.
    public static func probe(_ url: URL) -> TrackProbe {
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        do {
            return .frames(try AVAudioFile(forReading: url).length)
        } catch {
            logger.error("Audio file \(url.lastPathComponent, privacy: .public) is unreadable: \(String(describing: error), privacy: .public)")
            return .unreadable
        }
    }
}
