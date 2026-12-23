import Foundation
import Testing
@testable import FeedbackCore

@Test func onlyOldLeftoversOfOursAreRemoved() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("fr-leftovers-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    func file(_ name: String, daysOld: Double) throws {
        let url = root.appendingPathComponent(name)
        try Data("audio".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -daysOld * 86_400)], ofItemAtPath: url.path)
    }
    try file("fluidaudio-streaming-1.raw", daysOld: 2); try file("fluidaudio-streaming-2.raw", daysOld: 0.1)
    try file("fr-backfill-1", daysOld: 3); try file("someone-elses.raw", daysOld: 30)
    TemporaryFiles.removeAbandoned(in: root)
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() == ["fluidaudio-streaming-2.raw", "someone-elses.raw"])
}
