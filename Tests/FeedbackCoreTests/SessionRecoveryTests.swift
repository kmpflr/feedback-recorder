import Foundation
import Testing
@testable import FeedbackCore

private func session(in root: URL, name: String, state: RecordingState, startedAt: Date) throws -> SessionFolder {
    let folder = SessionFolder(url: root.appendingPathComponent(name, isDirectory: true))
    try FileManager.default.createDirectory(at: folder.shotsURL, withIntermediateDirectories: true)
    var s = SessionState(startedAt: startedAt, mode: .call, input: InputDevice(name: "x", uid: "x"), systemAudio: true,
                         engine: EngineInfo(name: "apple-speech", module: "SpeechTranscriber", locale: "en-US"), appVersion: "t")
    if state == .stopped { s.stop(reason: .user, at: startedAt.addingTimeInterval(60)) }
    try SessionState.encoder.encode(s).write(to: folder.stateURL)
    return folder
}

@Test func marksRecordingSessionsAsCrashedAndLeavesStoppedOnesAlone() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-recover-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let orphan = try session(in: root, name: "2026-09-02_1000", state: .recording, startedAt: Date(timeIntervalSince1970: 1000))
    let done = try session(in: root, name: "2026-09-02_0900", state: .stopped, startedAt: Date(timeIntervalSince1970: 500))
    try Data("junk".utf8).write(to: root.appendingPathComponent("notes.txt"))   // non-session entry is ignored
    let now = Date(timeIntervalSince1970: 5000)
    let recovered = SessionRecovery.recoverOrphans(root: root, now: now)
    #expect(recovered == [orphan.url])
    let s = try SessionState.decoder.decode(SessionState.self, from: Data(contentsOf: orphan.stateURL))
    #expect(s.state == .stopped && s.stopReason == .crash && s.stoppedAt == now)
    let d = try SessionState.decoder.decode(SessionState.self, from: Data(contentsOf: done.stateURL))
    #expect(d.stopReason == .user)
    #expect(SessionRecovery.newestSession(root: root)?.url == orphan.url)
}

@Test func latestSessionUsesMetadataAndNumericSuffixes() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-latest-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let date = Date(timeIntervalSince1970: 1000)
    _ = try session(in: root, name: "2026-01-01_1000_9", state: .stopped, startedAt: date)
    let tenth = try session(in: root, name: "2026-01-01_1000_10", state: .stopped, startedAt: date)
    #expect(SessionRecovery.newestSession(root: root) == tenth)
    let renamed = try session(in: root, name: "a-reviewed-session", state: .stopped, startedAt: date.addingTimeInterval(10))
    #expect(SessionRecovery.newestSession(root: root) == renamed)
}

/// The app may not be opened again for days. The recording did not go on until then.
@Test func aCrashedSessionKeepsTheLengthItHadReached() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-length-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let start = Date(timeIntervalSince1970: 1000), nextDay = start.addingTimeInterval(86_400)
    func recovered(_ folder: SessionFolder) throws -> SessionState {
        _ = SessionRecovery.recoverOrphans(root: root, now: nextDay)
        return try SessionState.decoder.decode(SessionState.self, from: Data(contentsOf: folder.stateURL))
    }
    let long = try session(in: root, name: "long", state: .recording, startedAt: start)
    var state = try SessionState.decoder.decode(SessionState.self, from: Data(contentsOf: long.stateURL))
    state.durationSeconds = 600
    try SessionState.encoder.encode(state).write(to: long.stateURL)
    let saved = try recovered(long)
    #expect(saved.stopReason == .crash && saved.durationSeconds == 600 && saved.stoppedAt == start.addingTimeInterval(600))

    // Killed before the length was first saved: the file's own date is the best there is.
    let short = try session(in: root, name: "short", state: .recording, startedAt: start)
    try FileManager.default.setAttributes([.modificationDate: start.addingTimeInterval(3)], ofItemAtPath: short.stateURL.path)
    #expect(try recovered(short).durationSeconds == 3)
}

@Test func oneSessionThatCannotBeSavedDoesNotStopTheOthers() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-locked-\(UUID())")
    let folders = try ["a", "b", "c"].map { try session(in: root, name: $0, state: .recording, startedAt: Date(timeIntervalSince1970: 1000)) }
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folders[1].url.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folders[1].url.path)
        try? FileManager.default.removeItem(at: root)
    }
    #expect(SessionRecovery.recoverOrphans(root: root) == [folders[0].url, folders[2].url])
}
