import Foundation

/// The lines of a finished transcript that carry speech: not its header, the recorder's own notes,
/// marks or images.
enum SpokenLines {
    static func of(_ transcript: String) -> [Substring] {
        transcript.split(whereSeparator: \.isNewline).filter { line in
            guard line.hasPrefix("["), let end = line.firstIndex(of: "]") else { return false }
            let said = line[line.index(after: end)...].drop { $0 == " " }
            return !said.hasPrefix("(") && !said.hasPrefix("★") && !said.hasPrefix("![")
        }
    }

    /// When the last of them starts.
    static func lastTime(in transcript: String) -> TimeInterval? {
        of(transcript).last.flatMap { line in Timestamp.parse(String(line.dropFirst().prefix { $0 != "]" })) }
    }
}
