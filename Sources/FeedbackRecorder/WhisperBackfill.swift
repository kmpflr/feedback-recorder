import Foundation
import FeedbackCore

enum WhisperError: LocalizedError {
    case noExecutable([String])
    case noModel([String])
    case failed(Int32, String)
    case timedOut(Duration)

    var errorDescription: String? {
        switch self {
        case .noExecutable(let tried):
            "whisper-cli not found (looked in \(tried.joined(separator: ", "))). brew install whisper-cpp"
        case .noModel(let tried):
            "no whisper model found (looked in \(tried.joined(separator: ", ")))"
        case .failed(let status, let stderr):
            "whisper-cli exited \(status)\(stderr.isEmpty ? "" : ": \(stderr)")"
        case .timedOut(let limit):
            "whisper-cli did not finish within \(limit)"
        }
    }
}

/// Re-reads the stretches the live transcriber dropped, with whisper.cpp against the session's own
/// audio files.
///
/// Used only when both whisper-cli and a model are installed; otherwise `AppleSpeechBackfill` does
/// this with nothing to install. Runs after the session has stopped and the tracks are final, so
/// nothing here is on the recording path: a slow whisper costs a note, never a word of audio. Each gap is cut out of the
/// track and passed on its own rather than re-reading the whole file, which keeps the work
/// proportional to what was actually lost.
final class WhisperBackfill: TranscriptBackfilling, @unchecked Sendable {
    let name = "whisper"
    private let locale: String
    private let timeout: Duration

    init(localeIdentifier: String, timeout: Duration = .seconds(600)) {
        self.locale = String(localeIdentifier.prefix(2))
        self.timeout = timeout
    }

    func recover(_ gap: TranscriptGap, folder: SessionFolder) async throws -> [TranscriptSegment] {
        let cli = try Self.locateExecutable()
        let model = try Self.locateModel()
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("fr-backfill-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let wav = scratch.appendingPathComponent("gap.wav")
        try AudioClip.extract(gap, of: folder, to: wav)
        let stem = scratch.appendingPathComponent("gap")
        try await run(cli: cli, model: model, wav: wav, outputStem: stem)
        let json = try Data(contentsOf: stem.appendingPathExtension("json"))
        return try WhisperTranscript.parse(json, channel: gap.channel, offsetBy: gap.trackStart)
    }

    // MARK: the subprocess

    private func run(cli: String, model: String, wav: URL, outputStem: URL) async throws {
        let result = try await LocalProcess.run(
            executable: URL(fileURLWithPath: cli),
            arguments: ["-m", model, "-f", wav.path, "-l", locale, "-oj", "-of", outputStem.path, "-np", "-nt"],
            timeout: timeout)
        if result.timedOut { throw WhisperError.timedOut(timeout) }
        guard result.status == 0 else {
            throw WhisperError.failed(result.status, String(result.stderr.suffix(300)))
        }
    }

    // MARK: finding whisper
    //
    // A GUI app inherits almost no PATH, so the usual locations are tried by hand. Both can be
    // overridden with `defaults write local.feedback-recorder whisperExecutable|whisperModel`.

    static let executableCandidates = [
        "/opt/homebrew/bin/whisper-cli",
        "/usr/local/bin/whisper-cli",
        "/opt/homebrew/opt/whisper-cpp/bin/whisper-cli",
    ]

    static let modelCandidates = [
        "/opt/homebrew/share/whisper-cpp/models/ggml-large-v3-turbo.bin",
        "/usr/local/share/whisper-cpp/models/ggml-large-v3-turbo.bin",
        "/opt/homebrew/share/whisper-cpp/models/ggml-base.en.bin",
    ]

    static var isInstalled: Bool { (try? locateExecutable()) != nil && (try? locateModel()) != nil }

    static func locateExecutable() throws -> String {
        if let set = Settings.whisperExecutable, FileManager.default.isExecutableFile(atPath: set) { return set }
        guard let found = executableCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw WhisperError.noExecutable(executableCandidates)
        }
        return found
    }

    static func locateModel() throws -> String {
        if let set = Settings.whisperModel, FileManager.default.fileExists(atPath: set) { return set }
        guard let found = modelCandidates.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
            throw WhisperError.noModel(modelCandidates)
        }
        return found
    }
}
