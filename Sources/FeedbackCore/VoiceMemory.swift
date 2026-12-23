import Foundation

/// Names speakers by voice from one recording to the next.
///
/// A voiceprint is a few hundred numbers that identify a person's voice. This exists only while the
/// user has asked for it, and holds nothing about anyone they have not named beyond the last few
/// recordings, which are kept so a name given later has a voice to go with.
public struct VoiceMemory: Codable, Sendable, Equatable {
    public struct Voice: Codable, Sendable, Equatable {
        public var name: String
        var prints: [[Float]]
    }
    struct Unnamed: Codable, Sendable, Equatable {
        var session: String
        var prints: [String: [Float]]
        /// What the user has called them since, by label.
        var names: [String: String] = [:]
    }

    public private(set) var voices: [Voice] = []
    private(set) var unnamed: [Unnamed] = []

    /// Across recordings the same person measured 0.65 and up and different people mostly below
    /// 0.45. A wrong name is worse than none, so a match has to be clear and clearly the best.
    static let match = 0.7
    static let lead = 0.1
    /// Alike enough to be one person for certain.
    static let samePerson = 0.85
    /// Several per person, since a new microphone or room moves a voice.
    static let printsPerVoice = 5
    static let sessionsKept = 20

    public init() {}

    /// The names of the voices recognised in a session, by label. Remembers the prints so that
    /// names given later in Recent recordings can be learned.
    public mutating func hear(_ prints: [String: [Float]], session: String) -> [String: String] {
        unnamed.removeAll { $0.session == session }
        unnamed.append(Unnamed(session: session, prints: prints))
        unnamed.removeFirst(max(0, unnamed.count - Self.sessionsKept))

        var candidates: [(label: String, name: String, score: Double)] = []
        for (label, print) in prints {
            let scores = voices.map { voice in
                (name: voice.name, score: voice.prints.map { DetectedVoices.similarity($0, print) }.max() ?? 0)
            }.sorted { $0.score > $1.score }
            guard let best = scores.first, best.score >= Self.match,
                  best.score - (scores.dropFirst().first?.score ?? 0) >= Self.lead else { continue }
            candidates.append((label, best.name, best.score))
        }
        // One person cannot be two voices in the same call, so the closest one gets the name.
        var names: [String: String] = [:]
        for candidate in candidates.sorted(by: { ($0.score, $1.label) > ($1.score, $0.label) })
        where !names.values.contains(candidate.name) { names[candidate.label] = candidate.name }
        return names
    }

    /// Learns the names the user gave the speakers of a session, by label. The voice heard there is
    /// filed under that name only, so changing a name moves it and clearing one removes it. A new name
    /// takes other recordings of the same voice along, which were filed under the old one. A merely
    /// similar voice stays: it may be the person this one was mistaken for.
    ///
    /// `confirming` holds the names that were already there and were left as they are. They add to what
    /// is known about a person and never move or bring back anything: an old transcript can still show a
    /// name that has been corrected or forgotten since.
    public mutating func learn(_ names: [String: String], confirming: [String: String] = [:], session: String) {
        guard let heard = unnamed.lastIndex(where: { $0.session == session }) else { return }
        for (label, name) in names.sorted(by: { $0.key < $1.key }) {
            guard let print = unnamed[heard].prints[label] else { continue }
            let name = SpeakerNames.clean(name)
            unnamed[heard].names[label] = name
            var moved: [[Float]] = []
            for index in voices.indices where voices[index].name != name {
                voices[index].prints.removeAll { other in
                    guard other != print else { return true }
                    guard name != nil, DetectedVoices.similarity(other, print) >= Self.samePerson else { return false }
                    moved.append(other); return true
                }
            }
            voices.removeAll { $0.prints.isEmpty }
            guard let name else { continue }
            if !voices.contains(where: { $0.name == name }) { voices.append(Voice(name: name, prints: [])) }
            let index = voices.firstIndex { $0.name == name }!
            voices[index].prints.removeAll { $0 == print }
            file(moved + [print], at: index)
        }
        for (label, name) in confirming.sorted(by: { $0.key < $1.key }) {
            guard let print = unnamed[heard].prints[label], let name = SpeakerNames.clean(name),
                  let index = voices.firstIndex(where: { $0.name == name }),
                  !voices.contains(where: { voice in
                      voice.name != name && voice.prints.contains { DetectedVoices.similarity($0, print) >= Self.samePerson }
                  }) else { continue }
            unnamed[heard].names[label] = name
            if !voices[index].prints.contains(print) { file([print], at: index) }
        }
    }

    private mutating func file(_ prints: [[Float]], at index: Int) {
        voices[index].prints += prints
        voices[index].prints.removeFirst(max(0, voices[index].prints.count - Self.printsPerVoice))
    }

    /// Removes a person, including where they were heard in recent recordings, named or not.
    public mutating func forget(_ name: String) {
        let known = voices.filter { $0.name == name }.flatMap(\.prints)
        voices.removeAll { $0.name == name }
        for index in unnamed.indices {
            let names = unnamed[index].names
            unnamed[index].prints = unnamed[index].prints.filter { label, print in
                names[label] != name && !known.contains { DetectedVoices.similarity($0, print) >= Self.match }
            }
            unnamed[index].names = names.filter { $0.value != name }
        }
    }
}

/// Recognises the voices of a session that has just finished.
public protocol VoiceRecognizing: Sendable {
    /// Voiceprints by transcript label in, names by label out, for the ones it knows.
    func names(for prints: [String: [Float]], in folder: SessionFolder) async -> [String: String]
}
