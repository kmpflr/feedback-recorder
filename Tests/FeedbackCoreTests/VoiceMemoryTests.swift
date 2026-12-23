import Foundation
import Testing
@testable import FeedbackCore

private let dana: [Float] = [1, 0, 0], danaLater: [Float] = [0.9, 0.3, 0.1]
private let kim: [Float] = [0, 1, 0], between: [Float] = [1, 0.9, 0]

@Test func aNamedVoiceIsRecognisedInTheNextRecording() {
    var memory = VoiceMemory()
    #expect(memory.hear(["Them 1": dana, "Them 2": kim], session: "/a") == [:])
    memory.learn(["Them 1": "Dana", "Them 2": ""], session: "/a")
    #expect(memory.voices.map(\.name) == ["Dana"])
    #expect(memory.hear(["Them 1": kim, "Them 2": danaLater], session: "/b") == ["Them 2": "Dana"])
}

@Test func aVoiceBetweenTwoPeopleIsNotNamed() {
    var memory = VoiceMemory()
    _ = memory.hear(["Them 1": dana, "Them 2": kim], session: "/a")
    memory.learn(["Them 1": "Dana", "Them 2": "Kim"], session: "/a")
    #expect(memory.hear(["Them": between], session: "/b") == [:])
}

@Test func onePersonIsNotNamedTwiceInACall() {
    var memory = VoiceMemory()
    _ = memory.hear(["Them": dana], session: "/a")
    memory.learn(["Them": "Dana"], session: "/a")
    #expect(memory.hear(["Them 1": danaLater, "Them 2": dana], session: "/b") == ["Them 2": "Dana"])
}

@Test func correctingANameMovesTheVoice() {
    var memory = VoiceMemory()
    _ = memory.hear(["Them": dana], session: "/a")
    memory.learn(["Them": "Kim"], session: "/a")
    memory.learn(["Them": "Dana"], session: "/a")
    #expect(memory.voices.map(\.name) == ["Dana"])
    #expect(memory.hear(["Them": danaLater], session: "/b") == ["Them": "Dana"])
}

/// Fixing the spelling in a later recording is a new name for the same voice, not a second person.
@Test func renamingSomeoneRecognisedByVoiceRenamesThemForGood() {
    var memory = VoiceMemory()
    _ = memory.hear(["Them": dana], session: "/a")
    memory.learn(["Them": "Dna"], session: "/a")
    #expect(memory.hear(["Them": danaLater], session: "/b") == ["Them": "Dna"])
    memory.learn(["Them": "Dana"], session: "/b")
    #expect(memory.voices.map(\.name) == ["Dana"] && memory.voices[0].prints.count == 2)
    #expect(memory.hear(["Them": [0.95, 0.1, 0]], session: "/c") == ["Them": "Dana"])
}

/// A wrong guess only happens between similar voices. Putting it right must not cost the person whose
/// voice it was taken for.
@Test func correctingAGuessKeepsThePersonItWasMistakenFor() {
    let similar: [Float] = [0.72, 0.694, 0]
    var memory = VoiceMemory()
    _ = memory.hear(["Them": dana], session: "/a")
    memory.learn(["Them": "Dana"], session: "/a")
    #expect(memory.hear(["Them": similar], session: "/b") == ["Them": "Dana"])
    memory.learn(["Them": "Kim"], session: "/b")
    #expect(memory.hear(["Them": dana], session: "/c") == ["Them": "Dana"])
    #expect(memory.hear(["Them": similar], session: "/d") == ["Them": "Kim"])
}

/// Saving the sheet for an old recording confirms the names it already had. That must not bring back
/// one that has been corrected since.
@Test func savingAnUnchangedNameDoesNotUndoACorrection() {
    var memory = VoiceMemory()
    _ = memory.hear(["Them 1": dana, "Them 2": kim], session: "/a")
    memory.learn(["Them 1": "Dna"], session: "/a")
    _ = memory.hear(["Them": danaLater], session: "/b")
    memory.learn(["Them": "Dana"], session: "/b")
    memory.learn(["Them 2": "Kim"], confirming: ["Them 1": "Dna"], session: "/a")
    #expect(memory.voices.map(\.name) == ["Dana", "Kim"])

    // The same when the old name is a real person who is still on file.
    var other = VoiceMemory()
    let sam: [Float] = [0, 0, 1]
    _ = other.hear(["Them 1": dana, "Them 2": sam], session: "/a")
    other.learn(["Them 1": "Sam", "Them 2": "Sam"], session: "/a")
    _ = other.hear(["Them": danaLater], session: "/b")
    other.learn(["Them": "Dana"], session: "/b")
    other.learn([:], confirming: ["Them 1": "Sam", "Them 2": "Sam"], session: "/a")
    #expect(other.hear(["Them": dana], session: "/c") == ["Them": "Dana"])
}

/// The voice is still recognisable as someone else's after the corrected recording's own print is gone.
@Test func anOldNameStaysCorrectedOnceItsPrintHasBeenReplaced() {
    var memory = VoiceMemory()
    let sam: [Float] = [0, 0, 1]
    _ = memory.hear(["Them": sam], session: "/sam"); memory.learn(["Them": "Sam"], session: "/sam")
    _ = memory.hear(["Them": dana], session: "/a"); memory.learn(["Them": "Sam"], session: "/a")
    for i in 1...VoiceMemory.printsPerVoice + 1 {
        _ = memory.hear(["Them": [1, Float(i) / 50, 0]], session: "/\(i)"); memory.learn(["Them": "Dana"], session: "/\(i)")
    }
    memory.learn([:], confirming: ["Them": "Sam"], session: "/a")
    #expect(memory.hear(["Them": dana], session: "/next") == ["Them": "Dana"])
}

/// A name given by voice and left as it was is the user's word that it was right.
@Test func confirmingARecognisedNameAddsTheVoice() {
    var memory = VoiceMemory()
    _ = memory.hear(["Them": dana], session: "/a")
    memory.learn(["Them": "Dana"], session: "/a")
    _ = memory.hear(["Them": danaLater], session: "/b")
    memory.learn([:], confirming: ["Them": "Dana"], session: "/b")
    #expect(memory.voices.map(\.name) == ["Dana"] && memory.voices[0].prints.count == 2)
    memory.forget("Dana")
    memory.learn([:], confirming: ["Them": "Dana"], session: "/b")
    #expect(memory.voices.isEmpty)
}

@Test func clearingANameForgetsThatVoice() {
    var memory = VoiceMemory()
    _ = memory.hear(["Them": dana], session: "/a")
    memory.learn(["Them": "Dana"], session: "/a")
    memory.learn(["Them": " "], session: "/a")
    #expect(memory.voices.isEmpty)
    #expect(memory.hear(["Them": dana], session: "/b") == [:])
}

@Test func forgettingSomeoneCoversEveryRecordingTheyWereNamedIn() throws {
    var memory = VoiceMemory()
    let unusual: [Float] = [0.5, 0, 0.866]                  // too far from the others to match them
    _ = memory.hear(["Them": unusual], session: "/first")
    memory.learn(["Them": "Dana"], session: "/first")
    for i in 0..<VoiceMemory.printsPerVoice {
        _ = memory.hear(["Them": [1, Float(i) / 100, 0]], session: "/\(i)")
        memory.learn(["Them": "Dana"], session: "/\(i)")
    }
    memory = try JSONDecoder().decode(VoiceMemory.self, from: JSONEncoder().encode(memory))
    memory.forget("Dana")
    #expect(memory.voices.isEmpty && memory.unnamed.allSatisfy(\.prints.isEmpty))
}

@Test func aFolderReachedThroughALinkIsTheSameFolder() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-link-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let real = root.appendingPathComponent("disk"), link = root.appendingPathComponent("sessions")
    let folder = try SessionFolder.create(root: real, startedAt: Date())
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
    #expect(SessionFolder(url: link.appendingPathComponent(folder.url.lastPathComponent)).realPath == folder.realPath)
}

@Test func onlyRecentUnnamedVoicesAreKept() {
    var memory = VoiceMemory()
    for i in 0..<30 { _ = memory.hear(["Them": dana], session: "/\(i)") }
    #expect(memory.unnamed.count == VoiceMemory.sessionsKept && memory.unnamed.last?.session == "/29")
    memory.learn(["Them": "Dana"], session: "/0")       // long gone
    #expect(memory.voices.isEmpty)
    for i in 10..<30 { memory.learn(["Them": "Dana"], session: "/\(i)") }
    #expect(memory.voices.first?.prints.count == 1)     // the same print is stored once
    _ = memory.hear(["Them 1": danaLater, "Them 2": kim], session: "/new")
    memory.forget("Dana")
    #expect(memory.voices.isEmpty && memory.unnamed.last?.prints == ["Them 2": kim])
}

@Test func namesRecognisedByVoiceAreMarkedUnconfirmedUntilSaved() {
    let turn = TranscriptEvent.turn(TranscriptSegment(channel: .them, start: 5, end: 6, text: "Yes.", speaker: SpeakerLabel(number: 2, certain: false)))
    let header = SessionHeader(title: "T", mode: .call, inputName: "Mic", startedText: "now")
    let text = TranscriptFormatter.render(header: header, events: [turn], names: ["Them 2": "Dana"])
    #expect(text.contains("- Named by voice: Them 2 is Dana. Not confirmed by anyone\n"))
    #expect(text.contains("[00:05] Dana (Them 2?): Yes."))
    let saved = SpeakerNames.applying(["Them 2": "Dana"], to: text)
    #expect(!saved.contains("Named by voice") && saved.contains("[00:05] Dana (Them 2?): Yes."))
}
