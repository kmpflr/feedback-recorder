import Foundation

/// How far a session's feedback has been worked through, read from the `feedback-items.md` the
/// feedback skill keeps in the session folder.
public struct FeedbackProgress: Sendable, Equatable {
    public var done = 0
    /// Items agreed or waiting to be picked.
    public var open = 0
    /// Items waiting for an answer from someone.
    public var questions = 0
    /// How far into the recording the review got, in session time.
    public var coveredThrough: TimeInterval?
    public init(done: Int = 0, open: Int = 0, questions: Int = 0, coveredThrough: TimeInterval? = nil) {
        self.done = done; self.open = open; self.questions = questions; self.coveredThrough = coveredThrough
    }

    public var isFinished: Bool { open == 0 && questions == 0 }

    /// Counts the checklist lines: `- [x]` done, `- [?]` a question, `- [ ]` open, `- [-]` decided
    /// against, which leaves nothing to do and is not counted. Anything else in the file is prose. A
    /// mark this does not know counts as open, so nothing looks finished because of a typo.
    public init(items text: String) {
        coveredThrough = text.firstMatch(of: #/covered-through:\s*\[?([\d:]+)/#).flatMap { Timestamp.parse(String($0.1)) }
        for line in text.split(whereSeparator: \.isNewline) {
            guard let match = line.firstMatch(of: #/^\s*[-*] \[\s*([^\s\[\]]?)\s*\] /#) else { continue }
            switch match.1 {
            case "x", "X": done += 1
            case "-": break
            case "?": questions += 1
            default: open += 1
            }
        }
    }

    /// For a list: "3 of 8 done", "2 questions left", "Done".
    public var summary: String {
        if isFinished { return "Done" }
        if open == 0 { return questions == 1 ? "1 question left" : "\(questions) questions left" }
        return "\(done) of \(done + open + questions) done"
    }
}
