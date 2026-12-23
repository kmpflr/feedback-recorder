import Foundation
import AVFAudio

public struct AudioChunk: @unchecked Sendable {
    public let channel: Channel
    public let buffer: AVAudioPCMBuffer
    public let hostTime: UInt64
    public init(channel: Channel, buffer: AVAudioPCMBuffer, hostTime: UInt64) {
        self.channel = channel; self.buffer = buffer; self.hostTime = hostTime
    }
}

public protocol AudioSource: Sendable {
    func start() async throws -> AsyncStream<AudioChunk>
    func stop() async
    /// Moves a running capture to another input device, keeping the same buffer stream. The
    /// default does nothing, for sources with no device to choose (the system-audio tap).
    /// Throwing leaves the capture on the device it was already using.
    func switchDevice(uid: String?) async throws
}

extension AudioSource {
    public func switchDevice(uid: String?) async throws {}
}

public protocol TranscriptionEngine: Sendable {
    func preferredFormat() async -> AVAudioFormat
    func start(channels: [Channel], vocabulary: [String]) async throws -> AsyncStream<TranscriptSegment>
    func feed(_ chunk: AudioChunk) async
    func finish() async throws
}

public protocol TrackWriting: Sendable {
    func start(channels: [Channel], format: AVAudioFormat, folder: SessionFolder) throws
    func write(_ chunk: AudioChunk) throws
    func finish() async throws
}

/// A stretch of one side's audio that produced no transcript, bounded by the transcript either
/// side of it: from the end of the last line before the gap to the start of the first line after.
/// `start`/`end` are session time; `trackStart`/`trackEnd` are the same stretch's position in that
/// side's audio file, which begins with the first buffer delivered rather than with the session.
public struct TranscriptGap: Sendable, Equatable {
    public var channel: Channel
    public var start: TimeInterval
    public var end: TimeInterval
    public var trackStart: TimeInterval
    public var trackEnd: TimeInterval
    /// Whether the transcript already carries a note that speech went untranscribed here.
    public var reported: Bool
    public var seconds: TimeInterval { max(0, end - start) }
    public init(channel: Channel, start: TimeInterval, end: TimeInterval, trackStart: TimeInterval, trackEnd: TimeInterval,
                reported: Bool = true) {
        self.channel = channel; self.start = start; self.end = end
        self.trackStart = trackStart; self.trackEnd = trackEnd; self.reported = reported
    }
}

/// Recovers speech the live transcriber dropped, from the audio the session has already written.
///
/// The session detects its own dropouts and annotates them; without this it then ships a
/// transcript it knows is incomplete, with the audio that would fill it sitting in the same folder.
public protocol TranscriptBackfilling: Sendable {
    /// What the transcript says re-read the audio, as in "12 s re-read by …".
    var name: String { get }
    /// Re-transcribes `gap` from `folder`'s audio, returning what it recovered in
    /// track time: seconds into that side's audio file. The controller places it in the session.
    /// Throws when the audio could not be read again, which the transcript then says.
    func recover(_ gap: TranscriptGap, folder: SessionFolder) async throws -> [TranscriptSegment]
}

public protocol ShotSource: Sendable {
    func start(folder: SessionFolder, sessionTime: @escaping @Sendable () -> TimeInterval) -> AsyncStream<ScreenshotEvent>
    func stop()
}

public struct SessionConfig: Sendable {
    public var root: URL
    public var mode: SessionMode
    public var input: InputDevice
    public var locale: String
    public var vocabulary: [String]
    public var vocabularyFileURL: URL?
    public var silencePeriod: TimeInterval?
    /// How long one side may stay silent while the other talks before the session says so.
    /// `nil` switches the check off.
    public var asymmetryPeriod: TimeInterval?
    public var engineInfo: EngineInfo
    public var appVersion: String
    public var timeZone: TimeZone
    /// The audio comes from files, faster than the transcriber can answer, so its being behind says
    /// nothing about lost speech.
    public var isReplay: Bool
    public init(root: URL, mode: SessionMode, input: InputDevice, locale: String, vocabulary: [String],
                vocabularyFileURL: URL?, silencePeriod: TimeInterval?, asymmetryPeriod: TimeInterval? = nil,
                engineInfo: EngineInfo, appVersion: String, timeZone: TimeZone = .current,
                isReplay: Bool = false) {
        self.root = root; self.mode = mode; self.input = input; self.locale = locale; self.vocabulary = vocabulary
        self.vocabularyFileURL = vocabularyFileURL; self.silencePeriod = silencePeriod; self.asymmetryPeriod = asymmetryPeriod
        self.engineInfo = engineInfo; self.appVersion = appVersion; self.timeZone = timeZone
        self.isReplay = isReplay
    }
}
