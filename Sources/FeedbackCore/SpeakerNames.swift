import Foundation

/// One of the labels a transcript uses for the people in it, as offered for naming.
public struct TranscriptSpeaker: Sendable, Equatable, Identifiable {
    /// The label the recorder gave, "Them 2" or "Me". Stays in the transcript after naming, so a
    /// wrong name can be put right and the side is never lost.
    public let label: String
    public var name: String?
    /// The longest thing they said, to recognise them by.
    public var quote: String
    public var id: String { label }
}

/// Reads and writes speaker names in a finished transcript: `Them 2:` becomes `Dana (Them 2):`.
public enum SpeakerNames {
    /// Label characters that would break the transcript's own grammar are not allowed in a name.
    private static let reserved = CharacterSet(charactersIn: ":()[]").union(.newlines).union(.controlCharacters)
    private static let maxLength = 60
    /// Starts the header line listing names that came from `VoiceMemory` rather than from a person.
    static let recognisedPrefix = "- Named by voice: "

    /// The name as it can be written, or nil when nothing usable is left.
    public static func clean(_ name: String) -> String? {
        let kept = String(String.UnicodeScalarView(name.unicodeScalars.map { reserved.contains($0) ? " " : $0 }))
        let words = kept.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.isEmpty ? nil : String(words.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
    }

    public static func labelled(_ label: String, name: String?) -> String {
        name.map { "\($0) (\(label))" } ?? label
    }

    private struct Line {
        var time: Substring, name: Substring?, side: Substring, unsure: Bool, text: Substring

        init?(_ line: Substring) {
            guard let match = line.firstMatch(of: #/^(\[[\d:]+\]) (?:([^:()\[\]]+) \(((?:Me|Them|Room)(?: \d+)?)(\?)?\)|((?:Me|Them|Room)(?: \d+)?)(\?)?): (.*)$/#),
                  let side = match.3 ?? match.5 else { return nil }
            time = match.1; name = match.2; self.side = side; unsure = match.4 != nil || match.6 != nil; text = match.7
        }
    }

    /// Everyone in the transcript, in the order they first speak. `Echo` is nobody.
    public static func speakers(in transcript: String) -> [TranscriptSpeaker] {
        var found: [TranscriptSpeaker] = []
        for line in transcript.split(separator: "\n").compactMap(Line.init) {
            if let index = found.firstIndex(where: { $0.label == line.side }) {
                if line.text.count > found[index].quote.count { found[index].quote = String(line.text) }
            } else {
                found.append(TranscriptSpeaker(label: String(line.side), name: line.name.map(String.init), quote: String(line.text)))
            }
        }
        return found
    }

    /// The transcript with `names` by label. A label that is not in `names` keeps what it has; one
    /// whose name is blank goes back to the plain label. Whoever saves names has seen the ones
    /// recognised by voice, so the header stops calling them unconfirmed.
    public static func applying(_ names: [String: String], to transcript: String) -> String {
        transcript.split(separator: "\n", omittingEmptySubsequences: false).filter { !$0.hasPrefix(recognisedPrefix) }.map { raw -> Substring in
            guard let line = Line(raw), let name = names[String(line.side)] else { return raw }
            let label = "\(line.side)\(line.unsure ? "?" : "")"
            return "\(line.time) \(labelled(label, name: clean(name))): \(line.text)"
        }.joined(separator: "\n")
    }
}
