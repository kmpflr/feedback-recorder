import EventKit
import FeedbackCore

/// Names to offer for a recording's speakers: whoever was invited to what was on the calendar then.
enum CalendarNames {
    enum Failure: LocalizedError {
        case denied, noEvent
        var errorDescription: String? {
            switch self {
            case .denied: "Calendar access is off. Allow it in System Settings → Privacy & Security → Calendars."
            case .noEvent: "No calendar event with named guests overlaps this recording."
            }
        }
    }

    /// Asks for calendar access the first time. Reads events around the recording and nothing else.
    static func invited(from start: Date, to end: Date) async throws -> [String] {
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw Failure.denied }
        let end = max(end, start.addingTimeInterval(60))
        func overlap(_ event: EKEvent) -> TimeInterval { min(event.endDate, end).timeIntervalSince(max(event.startDate, start)) }
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .filter { !$0.isAllDay && $0.status != .canceled && overlap($0) > 0 }
            .sorted { overlap($0) > overlap($1) }
        // The best-overlapping event first, then anything else at the same time: double bookings are
        // common and only the person naming the speakers knows which call this was.
        var names: [String] = []
        for person in events.flatMap({ ($0.attendees ?? []) + [$0.organizer].compactMap { $0 } })
        where person.participantType != .room && person.participantType != .resource {
            guard let name = person.name.flatMap(SpeakerNames.clean), !name.contains("@"), !names.contains(name) else { continue }
            names.append(name)
        }
        guard !names.isEmpty else { throw Failure.noEvent }
        return names
    }
}
