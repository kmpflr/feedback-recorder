import Foundation

/// Copies of session audio that a helper works on are deleted when it finishes. A crash or a
/// force-quit in the middle leaves them in the temporary folder.
public enum TemporaryFiles {
    /// Ours, and the uncompressed copy of a track FluidAudio makes. Another app using that library
    /// has files of the same name, so only old ones are taken to be abandoned.
    static let prefixes = ["fr-backfill-", "fluidaudio-streaming-"]

    public static func removeAbandoned(in folder: URL = FileManager.default.temporaryDirectory, now: Date = Date()) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where prefixes.contains(where: file.lastPathComponent.hasPrefix) {
            guard let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  now.timeIntervalSince(changed) > 86_400 else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }
}
