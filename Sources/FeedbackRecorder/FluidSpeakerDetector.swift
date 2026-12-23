import CoreML
import FluidAudio
import Foundation
import FeedbackCore

/// Tells voices apart with FluidAudio's offline pyannote Community-1 pipeline, on this Mac.
///
/// The model is downloaded once, from Hugging Face, into the app's own support folder. Audio is
/// never sent anywhere.
struct FluidSpeakerDetector: SpeakerDetecting {
    static var modelsURL: URL { Settings.appSupportURL.appendingPathComponent("Models", isDirectory: true) }

    /// Finer steps than the library's defaults, which drop short turns and merged two similar
    /// voices when tried on scripted conversations. One speaker at a time, because each word can
    /// only be given to one.
    private static var config: OfflineDiarizerConfig {
        OfflineDiarizerConfig(segmentationStepRatio: 0.1, minSegmentDuration: 0, exclusiveSegments: true)
    }

    static var isDownloaded: Bool {
        let folder = modelsURL.appendingPathComponent(Repo.diarizer.folderName, isDirectory: true)
        return ModelNames.OfflineDiarizer.requiredModels.allSatisfy {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }

    /// Downloads the model when it is missing, and loads it either way.
    static func prepare() async throws {
        try await OfflineDiarizerManager(config: config).prepareModels(directory: modelsURL)
    }

    func speakers(in track: URL) async throws -> DetectedVoices {
        // One manager per track: it holds the result of its own run and is not safe to share.
        let manager = OfflineDiarizerManager(config: Self.config)
        try await manager.prepareModels(directory: Self.modelsURL)
        do {
            let result = try await manager.process(track)
            return DetectedVoices(spans: result.segments.map {
                SpeakerSpan(voice: $0.speakerId, start: TimeInterval($0.startTimeSeconds), end: TimeInterval($0.endTimeSeconds))
            }, voiceprints: result.speakerDatabase ?? [:])
        } catch OfflineDiarizationError.noSpeechDetected {
            return DetectedVoices(spans: [])
        }
    }
}
