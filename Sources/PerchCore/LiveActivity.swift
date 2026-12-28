import Foundation

/// What the closed notch shows at its sides. Only one shows at a time.
public enum LiveActivity: Equatable, Sendable {
    /// Claude Code waits for an answer in this project.
    case approval(project: String)
    /// A short message that clears itself, such as a volume change.
    case notice(symbol: String, text: String)
    case timer(FocusTimer)
    case event(AgendaEvent)
    /// How many Claude Code sessions asked something and wait for the user.
    case waiting(Int)
    case media(NowPlaying)

    /// How soon before it starts an event appears.
    public static let eventLeadTime: TimeInterval = 10 * 60
    /// How long after it starts an online meeting stays, for joining late.
    public static let meetingGraceTime: TimeInterval = 5 * 60

    public static func current(
        approval: ApprovalRequest? = nil, notice: LiveActivity?, timer: FocusTimer?, events: [AgendaEvent],
        waiting: Int = 0, media: NowPlaying?, now: Date
    ) -> LiveActivity? {
        if let approval { return .approval(project: approval.project) }
        if let notice { return notice }
        if let timer, timer.isRunning { return .timer(timer) }
        if let event = dueEvent(in: events, now: now) { return .event(event) }
        if waiting > 0 { return .waiting(waiting) }
        if let media, media.isPlaying { return .media(media) }
        return nil
    }

    /// The event to remind of: the one whose start is closest, so that a meeting that has
    /// started makes way for the next event.
    public static func dueEvent(in events: [AgendaEvent], now: Date) -> AgendaEvent? {
        events
            .filter { event in
                let wait = event.start.timeIntervalSince(now)
                let isStillShown = wait > 0 || (event.joinURL != nil && wait > -meetingGraceTime && event.end > now)
                return !event.isAllDay && wait <= eventLeadTime && isStillShown
            }
            .min { abs($0.start.timeIntervalSince(now)) < abs($1.start.timeIntervalSince(now)) }
    }
}
