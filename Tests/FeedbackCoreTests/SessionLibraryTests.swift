import Foundation
import Testing
@testable import FeedbackCore

private func savedSession(root: URL, at seconds: TimeInterval) throws -> SessionFolder {
    let folder = try SessionFolder.create(root: root, startedAt: Date(timeIntervalSince1970: seconds))
    var state = SessionState(startedAt: Date(timeIntervalSince1970: seconds), mode: .call,
        input: InputDevice(name: "Synthetic microphone", uid: "fixture"), systemAudio: true,
        engine: EngineInfo(name: "fixture", module: "fixture", locale: "en-US"), appVersion: "test")
    state.stop(reason: .user, at: state.startedAt.addingTimeInterval(60))
    try SessionState.encoder.encode(state).write(to: folder.stateURL)
    return folder
}

@Test func libraryFindsPreviousLocationsAndDeduplicatesRoots() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-library-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let previous = root.appendingPathComponent("previous"), current = root.appendingPathComponent("current")
    let old = try savedSession(root: previous, at: 1000)
    let new = try savedSession(root: current, at: 2000)
    let result = SessionLibrary.load(roots: [previous, current, previous, root.appendingPathComponent("missing")])
    #expect(result.sessions.map(\.folder) == [new, old])
    #expect(result.warnings.isEmpty)
}

@Test func renamingKeepsSessionPathsAndMetadataUnchanged() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-library-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try savedSession(root: root, at: 1000)
    let original = try Data(contentsOf: folder.stateURL)
    let command = folder.feedbackCommand(for: .codex)
    try SessionLibrary.rename(folder, to: "  Checkout review  ")
    let session = try #require(SessionLibrary.load(roots: [root]).sessions.first)
    #expect(session.name == "Checkout review")
    #expect(try Data(contentsOf: folder.stateURL) == original)
    #expect(session.folder.feedbackCommand(for: .codex) == command)
    #expect(session.matches("checkout MICROPHONE"))
    #expect(!session.matches("checkout missing"))
    // Renaming does not open or require audio/transcript files.
    #expect(!FileManager.default.fileExists(atPath: folder.transcriptURL.path))
}

@Test func libraryReportsCorruptMetadataWithoutHidingValidSessions() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-library-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let valid = try savedSession(root: root, at: 1000)
    let corrupt = try savedSession(root: root, at: 2000)
    try Data("invalid json".utf8).write(to: corrupt.stateURL)
    let result = SessionLibrary.load(roots: [root])
    #expect(result.sessions.map(\.folder) == [valid])
    #expect(result.warnings.count == 1)
    #expect(throws: (any Error).self) { try SessionLibrary.rename(valid, to: "\n ") }
    #expect(throws: (any Error).self) { try SessionLibrary.rename(valid, to: String(repeating: "a", count: 121)) }
}

@Test func progressIsCountedFromTheSkillsChecklist() {
    let items = FeedbackProgress(items: """
    # Items
    covered-through: [31:05]

    - [x] 1. Disable Save until a workspace is selected — [00:34] Them — change
    - [X] 2. Widen the filter
      * [ ] 3. Add the supplier column
    - [?] 4. Clarify the sort order
    - [-] 5. Rename the page — decided against
    - [] 6. Typed by hand
    - [  ] 7. Also typed by hand
    - [x ] 8. Done by hand
    - [link](shots/001.png) is not an item, and neither is [ ] this.
    - [TBD] nor is this
    """)
    #expect(items == FeedbackProgress(done: 3, open: 3, questions: 1, coveredThrough: 1865))
    #expect(items.summary == "3 of 7 done" && !items.isFinished)
    #expect(FeedbackProgress(done: 3, questions: 1).summary == "1 question left")
    #expect(FeedbackProgress(done: 3).summary == "Done")
    // The skill ran and found nothing to do. That is finished, not untouched.
    #expect(FeedbackProgress(items: "covered-through: [31:05]\n").isFinished)
}

@Test func theLibraryKnowsWhatStillNeedsReview() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-progress-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    func session(_ minute: Int, items: String?, notes: Bool = false, stopped: Bool = true) throws {
        let start = Date(timeIntervalSince1970: Double(minute) * 60)
        let folder = try SessionFolder.create(root: root, startedAt: start)
        var state = SessionState(startedAt: start, mode: .call, input: InputDevice(name: "Mic", uid: ""), systemAudio: true,
                                 engine: EngineInfo(name: "e", module: "m", locale: "en-US"), appVersion: "1")
        if stopped { state.stop(reason: .user, at: start) }
        try SessionState.encoder.encode(state).write(to: folder.stateURL)
        try items.map { try Data($0.utf8).write(to: folder.feedbackItemsURL) }
        if notes { try Data("# Notes".utf8).write(to: folder.meetingNotesURL) }
    }
    try session(1, items: nil); try session(2, items: "- [ ] 1. A\n- [x] 2. B\n")
    try session(3, items: "- [x] 1. A\n"); try session(4, items: nil, stopped: false)
    try session(5, items: nil, notes: true); try session(6, items: "- [ ] 1. A\n", notes: true)
    let sessions = SessionLibrary.load(roots: [root]).sessions        // newest first
    #expect(sessions.map(\.needsReview) == [true, false, false, false, true, true])
    #expect(sessions.map(\.reviewSummary) == ["0 of 1 done", "Notes written", "Not reviewed", "Done", "1 of 2 done", "Not reviewed"])
}

/// The skill can be run while the call is still going.
@Test func aReviewThatStoppedPartWayIsNotDone() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-partial-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try savedSession(root: root, at: 1000)
    try Data("covered-through: [10:00]\n- [x] 1. A\n".utf8).write(to: folder.feedbackItemsURL)
    func summary(_ rest: String) throws -> String {
        try Data("# T\n\n[10:00] Them: Move it up.\n\(rest)".utf8).write(to: folder.transcriptURL)
        let session = try #require(SessionLibrary.load(roots: [root]).sessions.first)
        #expect(session.needsReview == (session.reviewSummary != "Done"))
        return session.reviewSummary
    }
    #expect(try summary("[50:00] Me: And one more thing.\n") == "Reviewed to 10:00")
    #expect(try summary("[10:08] Them 2: Yes.\n[50:00] (Me audio stopped delivering)\n[51:00] ★ marked\n") == "Done")
}

@Test func notesWrittenDuringTheMeetingAreNotTheLastWord() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-notes-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try savedSession(root: root, at: 1000)         // stops at 1060
    try Data("# Notes".utf8).write(to: folder.meetingNotesURL)
    for (written, summary) in [(1030.0, "Partial notes"), (1100.0, "Notes written")] {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: written)], ofItemAtPath: folder.meetingNotesURL.path)
        let session = try #require(SessionLibrary.load(roots: [root]).sessions.first)
        #expect(session.reviewSummary == summary && session.needsReview == (written < 1060))
    }
}

/// Notes can be read from the transcript during the meeting and saved just after it ends.
@Test func notesSayHowFarTheyGo() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-covered-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try savedSession(root: root, at: 1000)
    try Data("[00:10] Them: Hello.\n[50:00] Me: And one more thing.\n".utf8).write(to: folder.transcriptURL)
    for (covered, summary) in [("40:00", "Partial notes"), ("50:00", "Notes written")] {
        try Data("# Notes\n\n<!-- covered-through: [\(covered)] -->\n".utf8).write(to: folder.meetingNotesURL)
        #expect(try #require(SessionLibrary.load(roots: [root]).sessions.first).reviewSummary == summary)
    }
}

@Test func searchFindsWhatWasSaidAndShowsTheLine() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-search-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let start = Date(timeIntervalSince1970: 0)
    let folder = try SessionFolder.create(root: root, startedAt: start)
    let state = SessionState(startedAt: start, mode: .call, input: InputDevice(name: "Desk mic", uid: ""), systemAudio: true,
                             engine: EngineInfo(name: "e", module: "m", locale: "en-US"), appVersion: "1")
    try SessionState.encoder.encode(state).write(to: folder.stateURL)
    try Data("""
    # Session with a heading about exports

    - Mode: call (Me = microphone, Them = system audio)

    [00:05] (Me audio stopped delivering)
    [00:12] Them: Move the filter up.
    [01:40] Me: The Export needs a supplier column.
    [02:10] Them: And the export button is grey.
    """.utf8).write(to: folder.transcriptURL)
    let sessions = SessionLibrary.load(roots: [root]).sessions
    func hit(_ query: String) async -> String? {
        for await match in SessionLibrary.search(sessions, for: query) { return match.line }
        return nil
    }
    #expect(await hit("export") == "[01:40] Me: The Export needs a supplier column.")
    #expect(await hit("GRÉY export") == "[02:10] Them: And the export button is grey.")
    #expect(await hit("filter supplier") == "[00:12] Them: Move the filter up.")     // said, but never together
    #expect(await hit("desk supplier") == "[01:40] Me: The Export needs a supplier column.")
    #expect(await hit("filter invoice") == nil)
    for unsaid in ["heading", "heading supplier", "audio supplier", "delivering"] { #expect(await hit(unsaid) == nil) }
    #expect(await hit("  ") == nil)
}
