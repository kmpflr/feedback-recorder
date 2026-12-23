import Foundation
import FeedbackCore

/// Keeps `VoiceMemory` in one private file on this Mac, and only while the setting is on.
actor VoiceMemoryStore: VoiceRecognizing {
    static let shared = VoiceMemoryStore()
    static var url: URL { Settings.appSupportURL.appendingPathComponent("voices.json") }

    func names(for prints: [String: [Float]], in folder: SessionFolder) -> [String: String] {
        guard Settings.rememberVoices else { return [:] }
        var memory = load()
        let names = memory.hear(prints, session: folder.realPath)
        try? save(memory)
        return names
    }

    func learn(_ names: [String: String], confirming: [String: String], in folder: SessionFolder) throws {
        guard Settings.rememberVoices else { return }
        var memory = load()
        memory.learn(names, confirming: confirming, session: folder.realPath)
        try save(memory)
    }

    func known() -> [String] { load().voices.map(\.name).sorted() }

    func forget(_ name: String) throws {
        var memory = load()
        memory.forget(name)
        try save(memory)
    }

    func forgetEverything() throws {
        guard FileManager.default.fileExists(atPath: Self.url.path) else { return }
        try FileManager.default.removeItem(at: Self.url)
    }

    private func load() -> VoiceMemory {
        (try? JSONDecoder().decode(VoiceMemory.self, from: Data(contentsOf: Self.url))) ?? VoiceMemory()
    }

    private func save(_ memory: VoiceMemory) throws {
        try FileManager.default.createDirectory(at: Settings.appSupportURL, withIntermediateDirectories: true)
        try JSONEncoder().encode(memory).write(to: Self.url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.url.path)
        var url = Self.url, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
