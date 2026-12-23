import AVFAudio
import Foundation
import FeedbackCore

/// Cuts part of a finished track into a file of its own, for re-reading.
enum AudioClip {
    /// 16 kHz mono, which every speech engine here takes.
    static let rate: Double = 16_000

    private struct NoAudio: LocalizedError { var errorDescription: String? { "there is no saved audio for it" } }

    /// Cuts `gap` out of its side's track.
    static func extract(_ gap: TranscriptGap, of folder: SessionFolder, to output: URL) throws {
        let track = folder.track(for: gap.channel)
        guard FileManager.default.fileExists(atPath: track.path),
              try extract(track, from: gap.trackStart, to: gap.trackEnd, to: output) else { throw NoAudio() }
    }
    /// Writes `from`…`to` of `track` as a 16 kHz mono 16-bit WAV. Returns false when the range lies
    /// past the end of the recording, which a gap left open by a session that stopped mid-sentence
    /// can.
    ///
    /// The tracks are written at whatever format the speech engine asked for, which is 16 kHz
    /// today but is read from the hardware rather than assumed. Declaring 16 kHz in the output file
    /// while copying frames at some other rate would hand on a pitch-shifted recording and timings
    /// that drift against the transcript, so anything else is resampled rather than relabelled.
    static func extract(_ track: URL, from: TimeInterval, to: TimeInterval, to output: URL) throws -> Bool {
        let input = try AVAudioFile(forReading: track)
        let source = input.processingFormat
        let first = AVAudioFramePosition(max(0, from) * source.sampleRate)
        guard first < input.length else { return false }
        let wanted = AVAudioFrameCount(
            max(0, min(to - max(0, from), Double(input.length - first) / source.sampleRate)) * source.sampleRate)
        guard wanted > 0 else { return false }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let out = try AVAudioFile(forWriting: output, settings: settings,
                                  commonFormat: source.commonFormat, interleaved: source.isInterleaved)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: 8192) else { return false }

        // Only a rate change needs the converter; at the engine's own rate the frames go straight
        // out, and AVAudioFile does the 16-bit packing on write.
        let resampler: FormatConverter? = source.sampleRate == rate ? nil : try {
            guard let target = AVAudioFormat(commonFormat: source.commonFormat, sampleRate: rate,
                                             channels: 1, interleaved: source.isInterleaved) else {
                throw FormatConverterError.cannotConvert("\(source) -> \(rate) Hz mono")
            }
            return try FormatConverter(from: source, to: target)
        }()

        input.framePosition = first
        var remaining = wanted
        while remaining > 0 {
            try input.read(into: buffer, frameCount: min(remaining, buffer.frameCapacity))
            if buffer.frameLength == 0 { break }
            remaining -= buffer.frameLength
            if let resampler {
                let converted = try resampler.convert(buffer)
                if converted.frameLength > 0 { try out.write(from: converted) }
            } else {
                try out.write(from: buffer)
            }
        }
        if let resampler, let tail = try? resampler.flush(), tail.frameLength > 0 { try out.write(from: tail) }
        return true
    }
}
