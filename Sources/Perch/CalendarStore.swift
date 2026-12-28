import AppKit
import EventKit
import Observation
import PerchCore

/// Reads today's and tomorrow's events from the Mac's calendars.
@MainActor
@Observable
final class CalendarStore {
    private(set) var access: Access = .notAsked
    private(set) var events: [AgendaEvent] = []
    /// The keys of meetings joined from here, which need no more reminding.
    private var joined: Set<String> = []

    /// The event to remind of now, if any.
    var dueEvent: AgendaEvent? { LiveActivity.dueEvent(in: reminders, now: Date()) }

    /// The events that the closed notch may show.
    var reminders: [AgendaEvent] {
        events.filter { event in !(event.meetingKey.map(joined.contains) ?? false) }
    }

    @ObservationIgnored private let store = EKEventStore()
    /// The user's answer to the permission prompt, if it was shown since launch.
    @ObservationIgnored private var answer: Access?

    func start() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        // Also sent after waking up on another day.
        NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    /// Shows the macOS permission prompt. Only called when the user asks to connect.
    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] isGranted, _ in
            Task { @MainActor in
                self?.answer = isGranted ? .granted : .denied
                // It was opened without access, so it has to load the calendars again.
                self?.store.reset()
                self?.refresh()
            }
        }
    }

    func refresh() {
        access = Access(EKEventStore.authorizationStatus(for: .event), answer: answer)
        guard access == .granted else {
            events = []
            return
        }
        let today = Calendar.current.startOfDay(for: Date())
        guard let end = Calendar.current.date(byAdding: .day, value: 2, to: today) else { return }
        events = store.events(matching: store.predicateForEvents(withStart: today, end: end, calendars: nil))
            .filter { event in
                let isDeclined = event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined }
                return event.status != .canceled && isDeclined != true
            }
            .map { event in
                AgendaEvent(
                    // Repeats of one event share an identifier, so the start time tells them apart.
                    id: "\(event.eventIdentifier ?? "")-\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? "Untitled",
                    start: event.startDate,
                    end: event.endDate,
                    isAllDay: event.isAllDay,
                    joinURL: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes])
                )
            }
    }

    func join(_ event: AgendaEvent) {
        guard let url = event.joinURL, NSWorkspace.shared.open(url), let key = event.meetingKey else { return }
        // Opening the link long before the meeting is no reason to skip its reminder.
        if event.start.timeIntervalSinceNow <= LiveActivity.eventLeadTime { joined.insert(key) }
    }
}

extension Access {
    /// macOS can keep reporting "not determined" until the app restarts, even after the user
    /// answered the prompt. Then the answer counts.
    init(_ status: EKAuthorizationStatus, answer: Access?) {
        self = switch status {
        case .fullAccess: .granted
        case .notDetermined: answer ?? .notAsked
        default: .denied
        }
    }
}

#if DEBUG
extension CalendarStore {
    func showSample(_ events: [AgendaEvent], access: Access) {
        self.events = events
        self.access = access
    }
}
#endif
