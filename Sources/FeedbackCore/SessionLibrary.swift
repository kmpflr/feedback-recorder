import Foundation

public struct SavedSession: Identifiable, Sendable, Equatable {
    public var id: URL { folder.url }
    public let folder: SessionFolder
    public let state: SessionState
    public let customName: String?
    /// Nil when nobody has run the feedback skill on this session yet.
    public let progress: FeedbackProgress?
    /// Where the review stopped, when everything it found is dealt with but people went on talking.
    public let reviewedTo: TimeInterval?
    /// Whether the meeting notes skill has written notes for this session.
    public let hasNotes: Bool
    /// Notes written from a transcript that went on after them.
    public let notesArePartial: Bool
    public var name: String { customName ?? folder.url.lastPathComponent }

    /// Whether there is still something to do here. A recording in progress is not overdue.
    public var needsReview: Bool {
        guard state.state != .recording else { return false }
        return reviewedTo != nil || (progress.map { !$0.isFinished } ?? (!hasNotes || notesArePartial))
    }

    /// How far this session has got, for a list.
    public var reviewSummary: String {
        if let reviewedTo { return "Reviewed to \(Timestamp.format(reviewedTo))" }
        return progress?.summary ?? (!hasNotes ? "Not reviewed" : notesArePartial ? "Partial notes" : "Notes written")
    }

    private var details: String {
        "\(name) \(folder.url.lastPathComponent) \(state.mode.rawValue) \(state.input.name) \(state.startedAt.formatted(date: .abbreviated, time: .shortened))"
    }

    public func matches(_ query: String) -> Bool {
        let details = details
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { details.localizedStandardContains($0) }
    }

    /// The transcript line to show for `query`, when what was said is what makes this session match.
    /// Every term has to have been said or be in the session's details; the line is the one with the
    /// most of them.
    public func transcriptMatch(_ query: String) -> String? {
        let terms = Self.folded(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty, let text = try? String(contentsOf: folder.transcriptURL, encoding: .utf8),
              terms.allSatisfy({ text.localizedStandardContains($0) || self.details.localizedStandardContains($0) }) else { return nil }
        let lines = SpokenLines.of(text), details = Self.folded(details)
        // Folded once, all together: comparing line by line without case and accents takes seconds.
        let folded = Self.folded(lines.joined(separator: "\n"))
        guard terms.allSatisfy({ folded.contains($0) || details.contains($0) }) else { return nil }
        var best: (index: Int, count: Int)?
        for (index, line) in folded.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let count = terms.count { line.contains($0) }
            if count > (best?.count ?? 0) { best = (index, count) }
            if count == terms.count { break }
        }
        return best.map { String(lines[$0.index]) }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }
}

public enum SessionLibrary {
    private struct Label: Codable { let name: String }
    private static func labelURL(_ folder: SessionFolder) -> URL {
        folder.url.appendingPathComponent("session-label.json")
    }

    public struct Snapshot: Sendable {
        public var sessions: [SavedSession]
        public var warnings: [String]
    }

    /// Reads session metadata, optional display names, the feedback checklist and meeting notes. Never
    /// opens recordings. Opens a transcript only when its checklist is finished or it has notes, to see
    /// whether they reached the end.
    public static func load(roots: [URL]) -> Snapshot {
        var result = Snapshot(sessions: [], warnings: [])
        var seen: Set<URL> = []
        for root in Set(roots.map { $0.standardizedFileURL.resolvingSymlinksInPath() }).sorted(by: { $0.path < $1.path }) {
            guard FileManager.default.fileExists(atPath: root.path) else { continue }
            do {
                for entry in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) {
                    guard let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else {
                        result.warnings.append("Couldn’t inspect \(entry.lastPathComponent).")
                        continue
                    }
                    guard values.isDirectory == true, values.isSymbolicLink != true else { continue }
                    let folder = SessionFolder(url: entry.standardizedFileURL)
                    guard seen.insert(folder.url).inserted,
                          FileManager.default.fileExists(atPath: folder.stateURL.path) else { continue }
                    do {
                        let state = try SessionState.decoder.decode(SessionState.self, from: Data(contentsOf: folder.stateURL))
                        let label = (try? Data(contentsOf: labelURL(folder))).flatMap { try? JSONDecoder().decode(Label.self, from: $0) }
                        let progress = (try? String(contentsOf: folder.feedbackItemsURL, encoding: .utf8)).map(FeedbackProgress.init(items:))
                        result.sessions.append(SavedSession(
                            folder: folder, state: state, customName: label?.name,
                            progress: progress,
                            reviewedTo: progress.flatMap { $0.isFinished ? $0.coveredThrough : nil }.flatMap { goesOn(after: $0, in: folder) ? $0 : nil },
                            hasNotes: FileManager.default.fileExists(atPath: folder.meetingNotesURL.path),
                            notesArePartial: notesArePartial(folder, state)))
                    } catch {
                        result.warnings.append("Couldn’t read \(entry.lastPathComponent): \(error.localizedDescription)")
                    }
                }
            } catch { result.warnings.append("Couldn’t read \(root.lastPathComponent): \(error.localizedDescription)") }
        }
        result.sessions.sort {
            if $0.state.startedAt != $1.state.startedAt { return $0.state.startedAt > $1.state.startedAt }
            return $0.folder.url.path.compare($1.folder.url.path, options: .numeric) == .orderedDescending
        }
        return result
    }

    /// Splitting a line by speaker after the call can move its last words a little past where a review
    /// during the call stopped.
    private static let reviewSlack: TimeInterval = 30

    /// Whether people went on talking after `covered`.
    private static func goesOn(after covered: TimeInterval, in folder: SessionFolder) -> Bool {
        guard let transcript = try? String(contentsOf: folder.transcriptURL, encoding: .utf8),
              let last = SpokenLines.lastTime(in: transcript) else { return false }
        return last > covered + reviewSlack
    }

    /// The notes say how far they go. Ones that do not are judged by when they were last saved.
    private static func notesArePartial(_ folder: SessionFolder, _ state: SessionState) -> Bool {
        if let notes = try? String(contentsOf: folder.meetingNotesURL, encoding: .utf8), let covered = FeedbackProgress(items: notes).coveredThrough {
            return goesOn(after: covered, in: folder)
        }
        let written = (try? FileManager.default.attributesOfItem(atPath: folder.meetingNotesURL.path))?[.modificationDate] as? Date
        guard let written, let stoppedAt = state.stoppedAt else { return false }
        return written < stoppedAt
    }

    /// The transcript line that matches `query` in each of `sessions` that has one, as they are found.
    /// Reads every transcript, off the caller's thread, until the caller stops listening.
    public static func search(_ sessions: [SavedSession], for query: String) -> AsyncStream<(session: URL, line: String)> {
        AsyncStream { continuation in
            let work = Task.detached(priority: .userInitiated) {
                for session in sessions {
                    if Task.isCancelled { break }
                    if let line = session.transcriptMatch(query) { continuation.yield((session.id, line)) }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    /// A display name lives beside the recording, so existing paths and active writers stay valid.
    public static func rename(_ folder: SessionFolder, to text: String) throws {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 120, !name.contains(where: \.isNewline) else {
            throw LibraryError.invalidName
        }
        guard FileManager.default.fileExists(atPath: folder.stateURL.path) else { throw LibraryError.missingSession }
        let data = try JSONEncoder().encode(Label(name: name))
        try data.write(to: labelURL(folder), options: .atomic)
    }

    /// Writes speaker names into a finished session's transcript. A session still recording
    /// rewrites its transcript as it goes, which would undo them.
    public static func nameSpeakers(_ folder: SessionFolder, _ names: [String: String]) throws {
        guard let data = try? Data(contentsOf: folder.stateURL) else { throw LibraryError.missingSession }
        guard try SessionState.decoder.decode(SessionState.self, from: data).state == .stopped else { throw LibraryError.stillRecording }
        let transcript = try String(contentsOf: folder.transcriptURL, encoding: .utf8)
        try Data(SpeakerNames.applying(names, to: transcript).utf8).write(to: folder.transcriptURL, options: .atomic)
    }

    public enum LibraryError: LocalizedError {
        case invalidName, missingSession, stillRecording
        public var errorDescription: String? {
            switch self {
            case .invalidName: "Use a session name between 1 and 120 characters on one line."
            case .stillRecording: "Stop this recording before naming its speakers."
            case .missingSession: "This session is no longer available. Refresh the recordings list."
            }
        }
    }
}
