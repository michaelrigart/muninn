import Foundation
import os

private let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "pill")

/// Where the owner left the recording pill.
public final class RememberedPosition: @unchecked Sendable {
    private struct Stored: Codable {
        var x: Double
        var y: Double
    }

    private let file: URL

    public init(file: URL) {
        self.file = file
    }

    public func load() -> CGPoint? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        return CGPoint(x: stored.x, y: stored.y)
    }

    public func save(_ point: CGPoint) {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try StorageJSON.encoder().encode(Stored(x: point.x, y: point.y)).write(to: file, options: .atomic)
        } catch {
            logger.error("Could not write the pill position: \(error.localizedDescription, privacy: .public)")
        }
    }
}
