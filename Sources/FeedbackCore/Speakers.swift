import Foundation

/// One word of a transcript line with its own time range, so a line two people share can be split.
public struct SpokenWord: Sendable, Equatable {
    public var text: String          // as transcribed, including any leading space
    public var start: TimeInterval
    public var end: TimeInterval
    public init(text: String, start: TimeInterval, end: TimeInterval) {
        self.text = text; self.start = start; self.end = end
    }
}

/// Which of a side's voices a line belongs to. Numbers follow order of appearance on that side.
public struct SpeakerLabel: Sendable, Equatable {
    public var number: Int
    /// False when the voice was heard too briefly, or not separately, to be told apart reliably.
    public var certain: Bool
    public init(number: Int, certain: Bool) { self.number = number; self.certain = certain }
    /// The far side of the call, picked up by the microphone from the Mac's speakers.
    public static let echo = SpeakerLabel(number: 0, certain: true)
}

/// A stretch in which a detector heard one voice. `voice` is the detector's own identifier.
public struct SpeakerSpan: Sendable, Equatable {
    public var voice: String
    public var start: TimeInterval
    public var end: TimeInterval
    public init(voice: String, start: TimeInterval, end: TimeInterval) {
        self.voice = voice; self.start = start; self.end = end
    }
}

/// Tells voices on one finished audio track apart. Runs after recording has stopped.
public protocol SpeakerDetecting: Sendable {
    /// Voices in track time: seconds into `track`.
    func speakers(in track: URL) async throws -> DetectedVoices
}

/// What a detector heard on one track.
public struct DetectedVoices: Sendable, Equatable {
    public var spans: [SpeakerSpan]
    /// A numeric fingerprint per voice, comparable between voices by angle. May be empty.
    public var voiceprints: [String: [Float]]
    public init(spans: [SpeakerSpan], voiceprints: [String: [Float]] = [:]) {
        self.spans = spans; self.voiceprints = voiceprints
    }

    /// Two voiceprints at least this alike are one person. Across 31 real call tracks the same
    /// person scored 0.70 and up and different people almost always below 0.45.
    public static let sameVoice = 0.65

    public static func similarity(_ a: [Float], _ b: [Float]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot = 0.0, aa = 0.0, bb = 0.0
        for (x, y) in zip(a, b) { dot += Double(x * y); aa += Double(x * x); bb += Double(y * y) }
        return aa > 0 && bb > 0 ? dot / (aa * bb).squareRoot() : 0
    }

    /// The same spans with one person's voices under one identifier. Detectors split a person in
    /// two when their microphone or distance changes mid-call. The voice heard most keeps its name.
    public func unifyingSameVoice() -> DetectedVoices {
        var seconds: [String: TimeInterval] = [:]
        for span in spans { seconds[span.voice, default: 0] += span.end - span.start }
        var name: [String: String] = [:]
        var kept: [String] = []
        for voice in seconds.keys.sorted(by: { (seconds[$0]!, $1) > (seconds[$1]!, $0) }) {
            let match = kept.first { other in
                guard let a = voiceprints[voice], let b = voiceprints[other] else { return false }
                return Self.similarity(a, b) >= Self.sameVoice
            }
            if let match { name[voice] = match } else { kept.append(voice); name[voice] = voice }
        }
        return DetectedVoices(spans: spans.map { SpeakerSpan(voice: name[$0.voice]!, start: $0.start, end: $0.end) },
                              voiceprints: voiceprints.filter { kept.contains($0.key) })
    }
}

/// Assigns transcript lines to the voices found on their side.
///
/// Detection is dependable for a turn of a couple of seconds and close to a guess for a one-word
/// reply, so every label carries whether it can be relied on.
public struct SpeakerAttribution: Sendable {
    /// A voice heard for less than this in one turn is not enough to recognise it by.
    static let reliableTurn: TimeInterval = 1.5
    /// Pauses shorter than this, with nobody else speaking, belong to the same turn.
    static let turnGap: TimeInterval = 1.0
    /// What it takes to count as a speaker. Coughs, laughter, "mm-hm"s and cross-talk collect into
    /// voices of their own that never hold a turn; people do, even those who say little.
    static let speakerTurn: TimeInterval = 5
    static let speakerSeconds: TimeInterval = 10
    /// In a short recording nobody has 10 s to show, so this share of all speech is enough.
    static let speakerShare = 0.1
    /// A change of voice shorter than this in the middle of a line is boundary noise.
    static let strayRun: TimeInterval = 0.5

    private struct Turn { var speaker: Int; var start: TimeInterval; var end: TimeInterval }
    private let turns: [Turn]
    /// People on this side; echo is not one of them.
    public let speakerCount: Int
    private let hasEcho: Bool

    /// The voice behind each number, in order.
    private let voices: [String]

    /// `echoes` are voices whose lines are labelled Echo. `ignoring` are voices that are not people
    /// but whose turns may hold someone's words; those go to the nearest person.
    public init(spans: [SpeakerSpan], echoes: Set<String> = [], ignoring: Set<String> = []) {
        let voiced = Self.turns(in: spans.filter { $0.end > $0.start && !ignoring.contains($0.voice) }.sorted { ($0.start, $0.end) < ($1.start, $1.end) })
        let people = Self.people(in: voiced.filter { !echoes.contains($0.voice) })
        var numbers: [String: Int] = [:]
        let turns = Self.turns(in: voiced.filter { people.contains($0.voice) || echoes.contains($0.voice) }).map { turn in
            guard !echoes.contains(turn.voice) else { return Turn(speaker: 0, start: turn.start, end: turn.end) }
            let speaker = numbers[turn.voice] ?? numbers.count + 1
            numbers[turn.voice] = speaker
            return Turn(speaker: speaker, start: turn.start, end: turn.end)
        }
        self.turns = turns
        speakerCount = numbers.count
        voices = numbers.sorted { $0.value < $1.value }.map(\.key)
        hasEcho = turns.contains { $0.speaker == 0 }
    }

    /// Who is who on every side of a finished session, from the voices found and the lines transcribed.
    public static func attributions(spans: [Channel: [SpeakerSpan]], lines: [TranscriptSegment]) -> [Channel: SpeakerAttribution] {
        let leaked = leaked(in: spans[.me] ?? [], of: spans[.them] ?? [])
        let echoes = leaked.filter { voice in
            repeats(spans[.me]!.filter { $0.voice == voice }, mic: lines.filter { $0.channel == .me }, far: lines.filter { $0.channel == .them })
        }
        return Dictionary(uniqueKeysWithValues: spans.map { channel, spans in
            let echoes = channel == .me ? echoes : [], leaked = channel == .me ? leaked : []
            let first = SpeakerAttribution(spans: spans, echoes: echoes, ignoring: leaked.subtracting(echoes))
            let barelyHeard = first.voicesWithHardlyAnyWords(in: lines.filter { $0.channel == channel })
            guard !barelyHeard.isEmpty else { return (channel, first) }
            return (channel, SpeakerAttribution(spans: spans, echoes: echoes, ignoring: leaked.subtracting(echoes).union(barelyHeard)))
        })
    }

    private func voicesWithHardlyAnyWords(in lines: [TranscriptSegment]) -> Set<String> {
        guard speakerCount > 1 else { return [] }
        var words = Array(repeating: 0, count: voices.count + 1)
        for part in lines.flatMap(split) { words[part.speaker?.number ?? 0] += part.text.split(separator: " ").count }
        let all = words.reduce(0, +)
        return Set(voices.enumerated().filter { words[$0.offset + 1] < 5 && words[$0.offset + 1] * 10 < all }.map(\.element))
    }

    /// Whether what was transcribed during a leaked voice's turns is what the far side was saying
    /// just then. Otherwise the leak itself was too faint to transcribe, and the words belong to
    /// whoever spoke over it.
    private static func repeats(_ turns: [SpeakerSpan], mic: [TranscriptSegment], far: [TranscriptSegment]) -> Bool {
        func content(_ word: SpokenWord) -> String? {
            let letters = word.text.lowercased().filter(\.isLetter)
            return letters.count >= 4 ? letters : nil      // short words turn up everywhere
        }
        var said: [String: [TimeInterval]] = [:]
        for word in far.flatMap(\.words) { if let text = content(word) { said[text, default: []].append(word.start) } }
        var heard = 0, repeated = 0
        for word in mic.flatMap(\.words) where turns.contains(where: { $0.start < word.end && $0.end > word.start }) {
            guard let text = content(word) else { continue }
            heard += 1
            if said[text, default: []].contains(where: { abs($0 - word.start) <= 3 }) { repeated += 1 }
        }
        // Garbled as it is, 46-53% of real leakage repeated the far side; words spoken over it never did.
        return heard >= 8 && repeated * 10 >= heard * 3
    }

    /// The voices on a microphone that are the far side coming out of the Mac's speakers.
    ///
    /// Voiceprints cannot tell: the room changes a voice too much for it to match its original.
    /// Timing can. On 14 real calls a leaked voice spoke over the far side at least 76% of the time
    /// and a person in the room at most 30%.
    static func leaked(in mic: [SpeakerSpan], of far: [SpeakerSpan]) -> Set<String> {
        let slack = 0.5     // detectors place the edges of a turn slightly differently on each track
        var playing: [(start: TimeInterval, end: TimeInterval)] = []
        for span in far.sorted(by: { $0.start < $1.start }) {
            if let last = playing.last, span.start - slack <= last.end {
                playing[playing.count - 1].end = max(last.end, span.end + slack)
            } else {
                playing.append((span.start - slack, span.end + slack))
            }
        }
        var total: [String: TimeInterval] = [:], over: [String: TimeInterval] = [:]
        for span in mic {
            total[span.voice, default: 0] += span.end - span.start
            for p in playing where p.end > span.start && p.start < span.end {
                over[span.voice, default: 0] += min(p.end, span.end) - max(p.start, span.start)
            }
        }
        return Set(total.filter { $0.value >= 3 && over[$0.key, default: 0] / $0.value >= 0.55 }.keys)
    }

    /// Consecutive spans of one voice joined across short pauses.
    private static func turns(in spans: [SpeakerSpan]) -> [SpeakerSpan] {
        spans.reduce(into: []) { turns, span in
            if let last = turns.last, last.voice == span.voice, span.start - last.end < turnGap {
                turns[turns.count - 1].end = max(last.end, span.end)
            } else {
                turns.append(span)
            }
        }
    }

    /// The voices that held a real turn and spoke for long enough to be a participant.
    private static func people(in turns: [SpeakerSpan]) -> Set<String> {
        var longest: [String: TimeInterval] = [:], solid: [String: TimeInterval] = [:], all: TimeInterval = 0
        for turn in turns {
            let seconds = turn.end - turn.start
            all += seconds
            longest[turn.voice] = max(longest[turn.voice] ?? 0, seconds)
            if seconds >= reliableTurn { solid[turn.voice, default: 0] += seconds }
        }
        let enough = min(speakerSeconds, all * speakerShare)
        return Set(longest.filter { $0.value >= speakerTurn && solid[$0.key, default: 0] >= enough }.keys)
    }

    /// The line as one segment per speaker, in order. Unchanged when the side has a single voice:
    /// its plain label already says everything a number could.
    public func split(_ segment: TranscriptSegment) -> [TranscriptSegment] {
        guard speakerCount > 1 || hasEcho else { return [segment] }
        let words = segment.words.isEmpty
            ? [SpokenWord(text: segment.text, start: segment.start, end: segment.end)] : segment.words
        var runs: [Run] = []
        for word in words {
            let (turn, direct) = turn(for: word)
            let reliable = direct && turn.end - turn.start >= Self.reliableTurn
            if let last = runs.last, last.speaker == turn.speaker {
                runs[runs.count - 1].words.append(word)
                runs[runs.count - 1].certain = last.certain || reliable
            } else {
                runs.append(Run(speaker: turn.speaker, certain: reliable, words: [word]))
            }
        }
        return Self.absorbingStrays(runs).map { run in
            var part = segment
            part.speaker = run.speaker == 0 ? .echo : speakerCount > 1 ? SpeakerLabel(number: run.speaker, certain: run.certain) : nil
            guard !segment.words.isEmpty else { return part }
            part.words = run.words
            part.text = run.words.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            part.start = run.start
            part.end = run.end
            return part
        }
    }

    private struct Run {
        var speaker: Int
        var certain: Bool
        var words: [SpokenWord]
        var start: TimeInterval { words[0].start }
        var end: TimeInterval { words[words.count - 1].end }
    }

    private static func absorbingStrays(_ runs: [Run]) -> [Run] {
        var out: [Run] = []
        for (index, run) in runs.enumerated() {
            if let last = out.last {
                let stray = index + 1 < runs.count && runs[index + 1].speaker == last.speaker && run.end - run.start < strayRun
                if stray || last.speaker == run.speaker {
                    out[out.count - 1].words += run.words
                    if !stray { out[out.count - 1].certain = last.certain || run.certain }
                    continue
                }
            }
            out.append(run)
        }
        return out
    }

    /// The turn covering most of the word, or else the nearest person's, and whether it covered any.
    /// Only a word heard during an echo is one: with nobody numbered on the side, the rest is
    /// whoever was at the microphone.
    private func turn(for word: SpokenWord) -> (Turn, Bool) {
        func overlap(_ t: Turn) -> TimeInterval { min(t.end, word.end) - max(t.start, word.start) }
        let best = turns.max { overlap($0) < overlap($1) }!   // only called when there are turns
        if overlap(best) > 0 { return (best, true) }
        return (turns.filter { $0.speaker != 0 }.max { overlap($0) < overlap($1) }
            ?? Turn(speaker: 1, start: word.start, end: word.end), false)
    }
}
