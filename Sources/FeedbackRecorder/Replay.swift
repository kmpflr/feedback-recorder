import AVFAudio
import Foundation
import FeedbackCore

/// Runs existing audio files through the recording pipeline and writes an ordinary session:
///
///     FeedbackRecorder --replay <sessions-folder> <them-or-room.m4a> [<me.m4a>]
///
/// For trying transcription and speaker detection on a recording that already exists. One file is
/// a room recording; two are the sides of a call. Always detects speakers, whatever the setting.
enum Replay {
    static func run(_ arguments: [String]) async -> Int32 {
        guard arguments.count == 2 || arguments.count == 3 else {
            FileHandle.standardError.write(Data("usage: FeedbackRecorder --replay <sessions-folder> <them-or-room audio> [<me audio>]\n".utf8))
            return 2
        }
        do {
            try await AppleSpeechEngine.ensureAssets(localeIdentifier: Settings.localeIdentifier)
            let files = arguments.dropFirst().map { URL(fileURLWithPath: $0) }
            let mode: SessionMode = files.count == 2 ? .call : .room
            let sources: [Channel: FileSource] = mode == .call
                ? [.them: try FileSource(files[0], channel: .them), .me: try FileSource(files[1], channel: .me)]
                : [.room: try FileSource(files[0], channel: .room)]
            let length = FileSource.alignEnds(sources.values)
            let engine = AppleSpeechEngine(localeIdentifier: Settings.localeIdentifier)
            // The files arrive faster than they play, so the transcriber is still catching up when
            // they end and needs far longer than a live session's five seconds to finish.
            let controller = SessionController(sources: sources, engine: engine, trackWriter: AudioTrackWriter(),
                                               shotSource: NoShots(),
                                               backfill: AppleSpeechBackfill.preferred(localeIdentifier: Settings.localeIdentifier),
                                               speakerDetector: FluidSpeakerDetector(),
                                               segmentDrainTimeout: .seconds(1800))
            let folder = try await controller.start(config: SessionConfig(
                root: URL(fileURLWithPath: arguments[0], isDirectory: true), mode: mode,
                input: InputDevice(name: files.last!.lastPathComponent, uid: ""), locale: Settings.localeIdentifier,
                vocabulary: Vocabulary.load(from: Settings.vocabularyURL), vocabularyFileURL: Settings.vocabularyURL,
                silencePeriod: nil, engineInfo: engine.engineInfo, appVersion: Settings.appVersion, isReplay: true))
            for source in sources.values { await source.finished() }
            await controller.stop(reason: .user, length: length)
            print(folder.transcriptURL.path)
            return 0
        } catch {
            FileHandle.standardError.write(Data("replay failed: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }
}

/// Reads a file one buffer at a time as the session asks for them, stamped as if played live.
private final class FileSource: AudioSource, @unchecked Sendable {
    private let file: AVAudioFile
    private let channel: Channel
    private var startHost: UInt64 = 0
    /// Seconds into the session at which this file begins.
    private var delay: TimeInterval = 0
    var duration: TimeInterval { Double(file.length) / file.processingFormat.sampleRate }
    private let done: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation

    init(_ url: URL, channel: Channel) throws {
        file = try AVAudioFile(forReading: url)
        self.channel = channel
        (done, signal) = AsyncStream<Void>.makeStream()
    }

    /// A file starts with its side's first sound, which can be well into the call, but every side
    /// stops together. So a shorter file belongs at the end. Returns the length of the longest.
    static func alignEnds(_ sources: some Collection<FileSource>) -> TimeInterval {
        let longest = sources.map(\.duration).max() ?? 0
        for source in sources { source.delay = longest - source.duration }
        return longest
    }

    func start() async throws -> AsyncStream<AudioChunk> {
        startHost = mach_absolute_time()      // not before: the session's clock is only running now
        return AsyncStream { self.next() }
    }
    func stop() async { signal.finish() }
    /// Returns once the session has consumed the whole file.
    func finished() async { for await _ in done {} }

    private func next() -> AudioChunk? {
        let position = file.framePosition
        guard position < file.length,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096),
              (try? file.read(into: buffer)) != nil, buffer.frameLength > 0 else { signal.finish(); return nil }
        let seconds = delay + Double(position) / file.processingFormat.sampleRate
        return AudioChunk(channel: channel, buffer: buffer,
                          hostTime: startHost + UInt64(seconds / ChannelClock.machSecondsPerTick()))
    }
}

private struct NoShots: ShotSource {
    func start(folder: SessionFolder, sessionTime: @escaping @Sendable () -> TimeInterval) -> AsyncStream<ScreenshotEvent> {
        AsyncStream { $0.finish() }
    }
    func stop() {}
}
