import Foundation
import Testing
@testable import FeedbackCore

private func words(_ text: String, from start: TimeInterval, each: TimeInterval = 0.5) -> [SpokenWord] {
    text.split(separator: " ").enumerated().map { i, w in
        SpokenWord(text: (i == 0 ? "" : " ") + w, start: start + Double(i) * each, end: start + Double(i + 1) * each)
    }
}

private func line(_ text: String, from start: TimeInterval, each: TimeInterval = 0.5) -> TranscriptSegment {
    let w = words(text, from: start, each: each)
    return TranscriptSegment(channel: .them, start: start, end: w.last!.end, text: text, words: w)
}

@Test func aLineTwoPeopleShareIsSplitWhereTheVoiceChanges() {
    let attribution = SpeakerAttribution(spans: [
        SpeakerSpan(voice: "S7", start: 0, end: 2), SpeakerSpan(voice: "S3", start: 2, end: 8),
        SpeakerSpan(voice: "S7", start: 9, end: 15),
    ])
    let out = attribution.split(line("move the filter up no leave it there", from: 0))
    #expect(attribution.speakerCount == 2)
    #expect(out.map(\.text) == ["move the filter up", "no leave it there"])
    #expect(out.map(\.speaker) == [SpeakerLabel(number: 1, certain: true), SpeakerLabel(number: 2, certain: true)])
    #expect(out.map(\.start) == [0, 2] && out.map(\.end) == [2, 4])
}

@Test func speakersAreNumberedInTheOrderTheyAreFirstHeard() {
    let attribution = SpeakerAttribution(spans: [
        SpeakerSpan(voice: "S1", start: 10, end: 15), SpeakerSpan(voice: "S2", start: 0, end: 5),
    ])
    #expect(attribution.split(line("this is first here", from: 1)).first?.speaker?.number == 1)
    #expect(attribution.split(line("this is second here", from: 11)).first?.speaker?.number == 2)
}

@Test func aSideWithOneVoiceKeepsItsPlainLabel() {
    let attribution = SpeakerAttribution(spans: [SpeakerSpan(voice: "S1", start: 0, end: 5)])
    let original = line("only me here", from: 0)
    #expect(attribution.speakerCount == 1)
    #expect(attribution.split(original) == [original])
}

@Test func aShortReplyIsMarkedUncertain() {
    let attribution = SpeakerAttribution(spans: [
        SpeakerSpan(voice: "A", start: 0, end: 5), SpeakerSpan(voice: "B", start: 5.5, end: 6.5),
        SpeakerSpan(voice: "A", start: 7, end: 12), SpeakerSpan(voice: "B", start: 13, end: 19),
    ])
    #expect(attribution.split(line("newest first", from: 5.5)).first?.speaker == SpeakerLabel(number: 2, certain: false))
}

/// A short line inside someone's longer turn is as reliable as the turn itself.
@Test func aShortLineWithinALongerTurnIsCertain() {
    let attribution = SpeakerAttribution(spans: [
        SpeakerSpan(voice: "A", start: 0, end: 1), SpeakerSpan(voice: "A", start: 1.4, end: 3),
        SpeakerSpan(voice: "B", start: 4, end: 9), SpeakerSpan(voice: "A", start: 10, end: 16),
    ])
    #expect(attribution.split(line("and this", from: 0)).first?.speaker == SpeakerLabel(number: 1, certain: true))
}

@Test func speechNoVoiceWasDetectedInGoesToTheNearestSpeakerAndIsUncertain() {
    let attribution = SpeakerAttribution(spans: [
        SpeakerSpan(voice: "A", start: 0, end: 5), SpeakerSpan(voice: "B", start: 9, end: 15),
    ])
    #expect(attribution.split(line("right", from: 8.2)).first?.speaker == SpeakerLabel(number: 2, certain: false))
}

/// Word times and voice boundaries disagree by a fraction of a second at every change of speaker.
@Test func aStrayWordDoesNotBreakUpALine() {
    let attribution = SpeakerAttribution(spans: [
        SpeakerSpan(voice: "A", start: 0, end: 2), SpeakerSpan(voice: "B", start: 2, end: 2.3),
        SpeakerSpan(voice: "A", start: 2.3, end: 8), SpeakerSpan(voice: "B", start: 9, end: 15),
    ])
    let out = attribution.split(line("a b c d e f g h", from: 0.2, each: 0.4))
    #expect(out.map(\.text) == ["a b c d e f g h"])
    #expect(out.first?.speaker?.number == 1)
}

/// Lines recovered by another engine carry no word times, so they are attributed whole.
@Test func aLineWithoutWordTimesGoesToWhoeverSpokeMostOfIt() {
    let attribution = SpeakerAttribution(spans: [
        SpeakerSpan(voice: "A", start: 0, end: 3), SpeakerSpan(voice: "B", start: 3, end: 10),
        SpeakerSpan(voice: "A", start: 11, end: 17),
    ])
    let out = attribution.split(TranscriptSegment(channel: .them, start: 2, end: 8, text: "Recovered line."))
    #expect(out.map(\.text) == ["Recovered line."])
    #expect(out.first?.speaker == SpeakerLabel(number: 2, certain: true))
}

@Test func scrapsOfSoundAreNotASpeaker() {
    var spans = [SpeakerSpan(voice: "A", start: 0, end: 60), SpeakerSpan(voice: "B", start: 61, end: 90)]
    for i in 0..<12 { spans.append(SpeakerSpan(voice: "noise", start: 100 + Double(i) * 4, end: 102 + Double(i) * 4)) }
    let attribution = SpeakerAttribution(spans: spans)
    #expect(attribution.speakerCount == 2)
    #expect(attribution.split(line("mm hm", from: 100.2)).first?.speaker == SpeakerLabel(number: 2, certain: false))
}

/// A cough in the middle of a sentence must not leave two halves too short to trust.
@Test func aTurnCutByAScrapOfSoundIsStillOneTurn() {
    let attribution = SpeakerAttribution(spans: [
        SpeakerSpan(voice: "A", start: 0, end: 20), SpeakerSpan(voice: "B", start: 21, end: 22),
        SpeakerSpan(voice: "noise", start: 22, end: 22.4), SpeakerSpan(voice: "B", start: 22.4, end: 23.4),
        SpeakerSpan(voice: "B", start: 30, end: 45),
    ])
    #expect(attribution.split(line("so then", from: 21)).first?.speaker == SpeakerLabel(number: 2, certain: true))
}

@Test func aPersonWhoSaysLittleIsStillASpeaker() {
    let attribution = SpeakerAttribution(spans: [
        SpeakerSpan(voice: "A", start: 0, end: 900), SpeakerSpan(voice: "B", start: 901, end: 916),
    ])
    #expect(attribution.speakerCount == 2)
}

@Test func onePersonDetectedAsTwoVoicesIsUnified() {
    let voices = DetectedVoices(
        spans: [SpeakerSpan(voice: "a", start: 0, end: 10), SpeakerSpan(voice: "b", start: 11, end: 40), SpeakerSpan(voice: "c", start: 41, end: 60)],
        voiceprints: ["a": [1, 0.2], "b": [1, 0], "c": [0, 1]]).unifyingSameVoice()
    #expect(voices.spans.map(\.voice) == ["b", "b", "c"])
    #expect(Set(voices.voiceprints.keys) == ["b", "c"])
}

/// Without headphones the far side comes out of the speakers and into the microphone.
@Test func aMicVoiceThatOnlySpeaksOverTheFarSideIsLeakage() {
    let far = [SpeakerSpan(voice: "x", start: 0, end: 20), SpeakerSpan(voice: "y", start: 30, end: 50)]
    let mic = [SpeakerSpan(voice: "leak", start: 0.3, end: 19), SpeakerSpan(voice: "leak", start: 30.2, end: 49),
               SpeakerSpan(voice: "me", start: 18, end: 30), SpeakerSpan(voice: "guest", start: 51, end: 60)]
    #expect(SpeakerAttribution.leaked(in: mic, of: far) == ["leak"])
    #expect(SpeakerAttribution.leaked(in: mic, of: []) == [])
}

private func mic(_ text: String, from start: TimeInterval) -> TranscriptSegment {
    var segment = line(text, from: start); segment.channel = .me; return segment
}

/// The far side talks for 40 s, comes out of the speakers, and the user talks after it.
private let callWithLeakage: [Channel: [SpeakerSpan]] = [
    .them: [SpeakerSpan(voice: "x", start: 0, end: 40)],
    .me: [SpeakerSpan(voice: "leak", start: 0.3, end: 39), SpeakerSpan(voice: "me", start: 42, end: 70)],
]
private let farLine = line("please move that export button above the first table because people never find that button there", from: 10)

@Test func leakageThatRepeatsTheFarSideIsLabelledEchoAndIsNotASpeaker() {
    let leaked = mic("move that export button about the first table because purple never find", from: 10.8)
    let mine = mic("my own words here", from: 50)
    let found = SpeakerAttribution.attributions(spans: callWithLeakage, lines: [farLine, leaked, mine])
    #expect(found[.me]?.speakerCount == 1)
    let out = found[.me]!.split(leaked) + found[.me]!.split(mine)
    #expect(TranscriptFormatter.mergedLines(out.map(TranscriptEvent.turn))
        == ["[00:10] Echo: \(leaked.text)", "[00:50] Me: my own words here"])
}

/// People say "yeah, sure" while the other side talks, and those words land inside leaked audio.
/// They are the user's, and there is still only one person on this side.
@Test func whatTheUserSaysOverLeakageStaysTheirs() {
    let aside = mic("sure then rename every purple widget label before lunch with some shorter plain wording", from: 12)
    let found = SpeakerAttribution.attributions(spans: callWithLeakage, lines: [farLine, aside, mic("my own words here", from: 50)])
    #expect(found[.me]?.speakerCount == 1)
    #expect(found[.me]!.split(aside).map(\.speaker) == [nil])
}

/// Numbering a whole side because a second voice got one word helps nobody.
@Test func aVoiceWithHardlyAnyWordsIsNotNumbered() {
    let spans = [SpeakerSpan(voice: "a", start: 0, end: 40), SpeakerSpan(voice: "b", start: 41, end: 55)]
    let long = line(Array(repeating: "word", count: 60).joined(separator: " "), from: 1)
    let found = SpeakerAttribution.attributions(spans: [.them: spans], lines: [long, line("hm", from: 45)])
    #expect(found[.them]?.speakerCount == 1)
    let both = SpeakerAttribution.attributions(spans: [.them: spans], lines: [long, line("no leave it where it is now", from: 45)])
    #expect(both[.them]?.speakerCount == 2)
}

/// Echo is only ever claimed of speech heard during it, never as the nearest guess.
@Test func speechOutsideAnyEchoGoesToAPerson() {
    let attribution = SpeakerAttribution(spans: [
        SpeakerSpan(voice: "leak", start: 0, end: 20), SpeakerSpan(voice: "me", start: 40, end: 60),
    ], echoes: ["leak"])
    #expect(attribution.split(line("right", from: 21)).first?.speaker == nil)
}

/// Short answers are too little to number someone by. They are still not the far side.
@Test func echoIsNeverTheNearestGuessForSomeoneTooBriefToNumber() {
    let leaked = mic("move that export button about the first table because purple never find", from: 10.8)
    let during = mic("no delete that one", from: 42), later = mic("ship it on friday", from: 300), unheard = mic("nobody detected here", from: 600)
    let spans: [Channel: [SpeakerSpan]] = [
        .them: callWithLeakage[.them]!,
        .me: [SpeakerSpan(voice: "leak", start: 0.3, end: 39), SpeakerSpan(voice: "me", start: 42, end: 46), SpeakerSpan(voice: "me", start: 300, end: 303)],
    ]
    let found = SpeakerAttribution.attributions(spans: spans, lines: [farLine, leaked, during, later, unheard])[.me]!
    #expect([leaked, during, later, unheard].flatMap(found.split).map(\.speaker) == [.echo, nil, nil, nil])
}

@Test func voicesWithoutPrintsAreLeftAlone() {
    let voices = DetectedVoices(spans: [SpeakerSpan(voice: "a", start: 0, end: 10), SpeakerSpan(voice: "b", start: 11, end: 40)])
    #expect(voices.unifyingSameVoice() == voices)
}

@Test func speakersAreShownInTheLabelAndNeverMergedTogether() {
    func turn(_ s: TimeInterval, _ e: TimeInterval, _ t: String, _ n: Int, _ c: Bool = true) -> TranscriptEvent {
        .turn(TranscriptSegment(channel: .them, start: s, end: e, text: t, speaker: SpeakerLabel(number: n, certain: c)))
    }
    let lines = TranscriptFormatter.mergedLines([
        turn(0, 2, "Move the filter.", 1), turn(2.5, 4, "And widen it.", 1), turn(4.2, 6, "No, leave it.", 2), turn(6.2, 6.8, "Okay.", 1, false),
    ])
    #expect(lines == ["[00:00] Them 1: Move the filter. And widen it.", "[00:04] Them 2: No, leave it.", "[00:06] Them 1?: Okay."])
}
