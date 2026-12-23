import Testing
@testable import FeedbackCore

@Test func laterFirstBufferShiftsThatChannelForward() {
    var clock = ChannelClock(sessionStartHostTime: 1_000, secondsPerHostTick: 0.001)   // 1 tick = 1 ms
    clock.noteBuffer(channel: .me, hostTime: 1_000)
    clock.noteBuffer(channel: .them, hostTime: 1_400)                                 // tap started 400 ms late
    clock.noteBuffer(channel: .them, hostTime: 9_999)                                 // later buffers ignored
    #expect(clock.sessionTime(channel: .me, analyzerTime: 10) == 10)
    #expect(abs(clock.sessionTime(channel: .them, analyzerTime: 10) - 10.4) < 1e-9)
    #expect(abs(clock.sessionTime(hostTime: 3_500) - 2.5) < 1e-9)
}

@Test func unknownChannelHasZeroOffsetAndNeverGoesNegative() {
    let clock = ChannelClock(sessionStartHostTime: 5_000, secondsPerHostTick: 0.001)
    #expect(clock.sessionTime(channel: .room, analyzerTime: 3) == 3)
    #expect(clock.sessionTime(hostTime: 4_000) == 0)
}

/// Analyzer time and the audio file both count samples, so a stretch with no buffers is missing
/// from both and everything after it has to be moved forward by the length of the hole.
@Test func audioAfterADeliveryHoleKeepsItsSessionTime() {
    var clock = ChannelClock(sessionStartHostTime: 0, secondsPerHostTick: 0.001)
    for i in 0..<10 { clock.noteBuffer(channel: .them, hostTime: UInt64(2_000 + i * 1_000), audioSeconds: 1) }   // 2...12 s
    for i in 0..<10 { clock.noteBuffer(channel: .them, hostTime: UInt64(42_000 + i * 1_000), audioSeconds: 1) }  // 42...52 s
    #expect(abs(clock.sessionTime(channel: .them, analyzerTime: 5) - 7) < 1e-9)
    #expect(abs(clock.sessionTime(channel: .them, analyzerTime: 10) - 42) < 1e-9)
    #expect(abs(clock.sessionTime(channel: .them, analyzerTime: 10, isEnd: true) - 12) < 1e-9)
    #expect(abs(clock.sessionTime(channel: .them, analyzerTime: 15) - 47) < 1e-9)
}

@Test func trackTimeIsWhereASessionMomentSitsInTheAudioFile() {
    var clock = ChannelClock(sessionStartHostTime: 0, secondsPerHostTick: 0.001)
    for i in 0..<10 { clock.noteBuffer(channel: .them, hostTime: UInt64(2_000 + i * 1_000), audioSeconds: 1) }
    for i in 0..<10 { clock.noteBuffer(channel: .them, hostTime: UInt64(42_000 + i * 1_000), audioSeconds: 1) }
    #expect(clock.trackTime(channel: .them, sessionTime: 1) == 0)                    // before the track began
    #expect(abs(clock.trackTime(channel: .them, sessionTime: 7) - 5) < 1e-9)
    #expect(abs(clock.trackTime(channel: .them, sessionTime: 30) - 10) < 1e-9)       // inside the hole
    #expect(abs(clock.trackTime(channel: .them, sessionTime: 47) - 15) < 1e-9)
}

@Test func ordinaryBufferJitterIsNotADeliveryHole() {
    var clock = ChannelClock(sessionStartHostTime: 0, secondsPerHostTick: 0.001)
    for i in 0..<100 { clock.noteBuffer(channel: .me, hostTime: UInt64(i * 100 + (i % 2) * 40), audioSeconds: 0.1) }
    #expect(abs(clock.sessionTime(channel: .me, analyzerTime: 9) - 9) < 1e-9)
}

/// Each break is too short to count alone, but together they would put the track far behind.
@Test func manyShortBreaksDoNotAddUp() {
    var clock = ChannelClock(sessionStartHostTime: 0, secondsPerHostTick: 0.001)
    for minute in 0..<60 {
        for second in 0..<60 {
            clock.noteBuffer(channel: .me, hostTime: UInt64(minute * 60_400 + second * 1_000), audioSeconds: 1)
        }
    }
    #expect(abs(clock.sessionTime(channel: .me, analyzerTime: 3_599) - 3_622.6) <= ChannelClock.holeThreshold)
    #expect(abs(clock.trackTime(channel: .me, sessionTime: 3_622.6) - 3_599) <= ChannelClock.holeThreshold)
}

/// Audio labelled with too low a rate counts for more time than it took, which must not hide the break
/// when the user then switches to a microphone that works.
@Test func aBreakAfterOvercountedAudioPutsTheTrackBackInStep() {
    var clock = ChannelClock(sessionStartHostTime: 0, secondsPerHostTick: 0.001)
    for i in 0..<600 { clock.noteBuffer(channel: .me, hostTime: UInt64(i * 100), audioSeconds: 0.2) }             // 60 s, counted as 120
    for i in 0..<200 { clock.noteBuffer(channel: .me, hostTime: UInt64(61_500 + i * 100), audioSeconds: 0.1) }
    #expect(abs(clock.sessionTime(channel: .me, analyzerTime: 130) - 71.5) < 1e-6)
    #expect(abs(clock.trackTime(channel: .me, sessionTime: 71.5) - 130) < 1e-6)
}
