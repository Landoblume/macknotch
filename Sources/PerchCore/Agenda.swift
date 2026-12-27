import Foundation

public struct AgendaEvent: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// Joins the online meeting, if the event has one.
    public var joinURL: URL?

    /// The same for copies of one meeting in several calendars.
    public var meetingKey: String? {
        joinURL.map { "\($0.absoluteString) \(start.timeIntervalSince1970)" }
    }

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, joinURL: URL? = nil) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.joinURL = joinURL
    }
}

public enum Agenda {
    /// Events that have not ended: timed ones first by start, then all-day ones. The due event
    /// takes the last place if there would be no room for it.
    public static func upcoming(
        _ events: [AgendaEvent], now: Date, limit: Int, due: AgendaEvent? = nil
    ) -> [AgendaEvent] {
        let sorted = events
            .filter { $0.end > now }
            .sorted { ($0.isAllDay ? 1 : 0, $0.start, $0.title) < ($1.isAllDay ? 1 : 0, $1.start, $1.title) }
        let first = sorted.prefix(limit)
        guard let due, sorted.contains(due), !first.contains(due) else { return Array(first) }
        return first.dropLast() + [due]
    }

    /// "Now", "In 12 min", "In 2 h 5 min", "All day", or "Tomorrow".
    public static func relativeLabel(
        for event: AgendaEvent, now: Date, calendar: Calendar = .current
    ) -> String {
        let startsLaterDay = event.start > now && !calendar.isDate(event.start, inSameDayAs: now)
        if startsLaterDay {
            let days = calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: event.start)
            ).day ?? 0
            return days == 1 ? localized("Tomorrow") : localized("In %@ days", "\(days)")
        }
        if event.isAllDay { return localized("All day") }
        if event.start <= now { return localized("Now") }
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 60 { return localized("In %@ min", "\(minutes)") }
        return minutes % 60 == 0 ? localized("In %@ h", "\(minutes / 60)")
            : localized("In %@ h %@ min", "\(minutes / 60)", "\(minutes % 60)")
    }
}
