import EventKit
import SnugbarCore

struct Meeting: Equatable, Sendable {
    let title: String
    let start: Date
    let end: Date
    let link: URL?
}

enum MeetingAccess: Equatable, Sendable { case notAsked, allowed, refused }

/// The next event in the user's calendar. Read only while its card in the notch is open or its widget is in the Dock, and
/// never saved.
@MainActor
protocol MeetingReading: AnyObject {
    var access: MeetingAccess { get }
    func ask() async
    func next(at now: Date) -> Meeting?
}

final class CalendarMeetings: MeetingReading {
    private var store: EKEventStore?

    var access: MeetingAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .allowed
        case .notDetermined: .notAsked
        default: .refused
        }
    }

    func ask() async {
        let store = EKEventStore()
        _ = try? await store.requestFullAccessToEvents()
    }

    func next(at now: Date) -> Meeting? {
        guard access == .allowed else { return nil }
        let store = store ?? EKEventStore()
        self.store = store
        let range = store.predicateForEvents(
            withStart: now, end: now.addingTimeInterval(86_400), calendars: nil)
        let event = store.events(matching: range)
            .filter { !$0.isAllDay && $0.status != .canceled && $0.endDate > now }
            .min { $0.startDate < $1.startDate }
        return event.map {
            Meeting(
                title: $0.title ?? "", start: $0.startDate, end: $0.endDate,
                link: MeetingLink.find(in: [$0.url?.absoluteString, $0.location, $0.notes]))
        }
    }
}
