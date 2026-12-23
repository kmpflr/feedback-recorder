import AVFAudio
import Foundation
import Speech
import FeedbackCore

/// Re-reads the stretches the live transcriber left empty with a fresh pass of the same on-device
/// recognizer, which needs nothing installed.
///
/// Starting over is the point: the live analyzer runs for the whole call, and a dropout is that one
/// long run losing its way. Each gap gets an analyzer of its own that hears only the gap.
struct AppleSpeechBackfill: TranscriptBackfilling {
    let name = "a second pass"
    let localeIdentifier: String

    /// Whisper when the user has gone to the trouble of installing it with a model, otherwise this.
    static func preferred(localeIdentifier: String) -> any TranscriptBackfilling {
        WhisperBackfill.isInstalled ? WhisperBackfill(localeIdentifier: localeIdentifier)
            : AppleSpeechBackfill(localeIdentifier: localeIdentifier)
    }

    func recover(_ gap: TranscriptGap, folder: SessionFolder) async throws -> [TranscriptSegment] {
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("fr-backfill-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let clip = scratch.appendingPathComponent("gap.wav")
        try AudioClip.extract(gap, of: folder, to: clip)
        return try await read(clip, channel: gap.channel, offsetBy: gap.trackStart)
    }

    private func read(_ clip: URL, channel: Channel, offsetBy offset: TimeInterval) async throws -> [TranscriptSegment] {
        let transcriber = AppleSpeechEngine.makeTranscriber(locale: Locale(identifier: localeIdentifier))
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        async let lines: [TranscriptSegment] = {
            var lines: [TranscriptSegment] = []
            for try await result in transcriber.results where result.isFinal {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                lines.append(TranscriptSegment(
                    channel: channel, start: offset + result.range.start.seconds, end: offset + result.range.end.seconds,
                    text: text, words: AppleSpeechEngine.words(in: result.text).map {
                        SpokenWord(text: $0.text, start: offset + $0.start, end: offset + $0.end)
                    }))
            }
            return lines
        }()
        try await analyzer.start(inputAudioFile: AVAudioFile(forReading: clip), finishAfterFile: true)
        return try await lines
    }
}
