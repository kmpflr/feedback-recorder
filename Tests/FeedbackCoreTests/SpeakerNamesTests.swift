import Foundation
import Testing
@testable import FeedbackCore

private let transcript = """
# Feedback session 2026-01-01 10:00

- Mode: call (Me = microphone, Them = system audio)

[00:02] Them 1: Move it up.
[00:05] Them 2: Leave the filter where it is, please.
[00:07] Me: Them 2: is that right?
[00:09] Them 2?: Yes.
[00:10] Echo: filter where it is
[00:11] (Them: speech resumed)
[00:12] ★ marked
[1:02:05] Them 1: Then widen the table, and move it up.

"""

@Test func everyVoiceIsOfferedOnceWithSomethingTheySaid() {
    #expect(SpeakerNames.speakers(in: transcript) == [
        TranscriptSpeaker(label: "Them 1", name: nil, quote: "Then widen the table, and move it up."),
        TranscriptSpeaker(label: "Them 2", name: nil, quote: "Leave the filter where it is, please."),
        TranscriptSpeaker(label: "Me", name: nil, quote: "Them 2: is that right?"),
    ])
}

@Test func namingRewritesTheLabelsAndNothingElse() {
    let named = SpeakerNames.applying(["Them 2": "Dana Diaz", "Me": ""], to: transcript)
    #expect(named == transcript
        .replacingOccurrences(of: "[00:05] Them 2:", with: "[00:05] Dana Diaz (Them 2):")
        .replacingOccurrences(of: "[00:09] Them 2?:", with: "[00:09] Dana Diaz (Them 2?):"))
    #expect(SpeakerNames.speakers(in: named).map(\.name) == [nil, "Dana Diaz", nil])
    // A label that is not mentioned keeps its name; a blank one goes back to plain.
    #expect(SpeakerNames.applying(["Them 1": "Kim"], to: named).contains("Dana Diaz (Them 2):"))
    #expect(SpeakerNames.applying(["Them 2": " "], to: named) == transcript)
    #expect(SpeakerNames.applying(["Them 2": "Sam"], to: named).contains("[00:09] Sam (Them 2?): Yes."))
}

@Test func aNameCannotBreakTheTranscript() {
    #expect(SpeakerNames.clean("  Dana:\n (she) [guest]  ") == "Dana she guest")
    #expect(SpeakerNames.clean("(): ") == nil)
    #expect(SpeakerNames.clean(String(repeating: "a", count: 200))?.count == 60)
    let odd = SpeakerNames.applying(["Them 1": "D(1): x"], to: transcript)
    #expect(SpeakerNames.speakers(in: odd).first?.name == "D 1 x")
}

@Test func onlyAFinishedSessionCanBeNamed() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-names-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try SessionFolder.create(root: root, startedAt: Date(timeIntervalSince1970: 0))
    var state = SessionState(startedAt: Date(timeIntervalSince1970: 0), mode: .call, input: InputDevice(name: "Mic", uid: ""),
                             systemAudio: true, engine: EngineInfo(name: "e", module: "m", locale: "en-US"), appVersion: "1")
    try Data(transcript.utf8).write(to: folder.transcriptURL)
    try SessionState.encoder.encode(state).write(to: folder.stateURL)
    #expect(throws: SessionLibrary.LibraryError.self) { try SessionLibrary.nameSpeakers(folder, ["Them 1": "Kim"]) }
    state.stop(reason: .user, at: Date(timeIntervalSince1970: 60))
    try SessionState.encoder.encode(state).write(to: folder.stateURL)
    try SessionLibrary.nameSpeakers(folder, ["Them 1": "Kim"])
    #expect(try String(contentsOf: folder.transcriptURL, encoding: .utf8).contains("[00:02] Kim (Them 1): Move it up."))
}
