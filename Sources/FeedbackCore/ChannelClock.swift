import Foundation

/// Aligns per-channel audio time to the session clock.
///
/// The transcriber and the audio file both count samples, so for either of them "second 10" is the
/// tenth second of audio that was *delivered*. That differs from session time by however late the
/// channel started, and again by every stretch in which it delivered nothing: the output device
/// changed, the machine slept, the tap had nothing to play. Each such break starts a new span.
public struct ChannelClock: Sendable {
    /// A run of continuous delivery: where it starts in the channel's audio, and in the session.
    private struct Span { var track: TimeInterval; var session: TimeInterval }

    /// Buffers arrive with some jitter. A new span starts after a break longer than this, or once many
    /// shorter ones have put the channel's audio this far behind.
    static let holeThreshold: TimeInterval = 0.5

    public let sessionStartHostTime: UInt64
    private let secondsPerHostTick: Double
    private var spans: [Channel: [Span]] = [:]
    /// Audio delivered so far per channel, and the session time at which the next buffer is due.
    private var delivered: [Channel: TimeInterval] = [:]
    private var due: [Channel: TimeInterval] = [:]

    public init(sessionStartHostTime: UInt64, secondsPerHostTick: Double = ChannelClock.machSecondsPerTick()) {
        self.sessionStartHostTime = sessionStartHostTime
        self.secondsPerHostTick = secondsPerHostTick
    }

    public mutating func noteBuffer(channel: Channel, hostTime: UInt64, audioSeconds: TimeInterval = 0) {
        let arrival = seconds(from: sessionStartHostTime, to: hostTime)
        let track = delivered[channel] ?? 0
        if let span = spans[channel]?.last {
            let expected = min(due[channel] ?? arrival, span.session + track - span.track)
            if audioSeconds > 0, arrival - expected > Self.holeThreshold {
                spans[channel]?.append(Span(track: track, session: arrival))
            }
        } else {
            spans[channel] = [Span(track: 0, session: arrival)]
        }
        delivered[channel] = track + audioSeconds
        due[channel] = arrival + audioSeconds
    }

    /// Session time of a moment in the channel's audio. The last sample before a break and the first
    /// one after it share a track time; `isEnd` picks the earlier reading, for the end of a segment.
    public func sessionTime(channel: Channel, analyzerTime: TimeInterval, isEnd: Bool = false) -> TimeInterval {
        guard let spans = spans[channel], let first = spans.first else { return max(0, analyzerTime) }
        let span = spans.last { isEnd ? $0.track < analyzerTime : $0.track <= analyzerTime } ?? first
        return max(0, span.session + analyzerTime - span.track)
    }

    /// Where a session moment sits in the channel's audio file. A moment when nothing was being
    /// delivered maps to the break itself: the point where the audio stopped and later resumed.
    public func trackTime(channel: Channel, sessionTime: TimeInterval) -> TimeInterval {
        guard let spans = spans[channel] else { return max(0, sessionTime) }
        guard let index = spans.lastIndex(where: { $0.session <= sessionTime }) else { return 0 }
        let track = spans[index].track + sessionTime - spans[index].session
        return index + 1 < spans.count ? min(track, spans[index + 1].track) : track
    }

    public func sessionTime(hostTime: UInt64) -> TimeInterval {
        max(0, seconds(from: sessionStartHostTime, to: hostTime))
    }

    private func seconds(from a: UInt64, to b: UInt64) -> TimeInterval {
        Double(Int64(bitPattern: b &- a)) * secondsPerHostTick
    }

    public static func machSecondsPerTick() -> Double {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1e9
    }
}
