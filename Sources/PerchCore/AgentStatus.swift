import Foundation

/// What a Claude Code session is doing.
public enum AgentState: Int, Comparable, Sendable {
    case needsYou, working, done

    public static func < (a: AgentState, b: AgentState) -> Bool { a.rawValue < b.rawValue }
}

/// The last thing that a running session's hooks told Perch.
public struct AgentStatus: Equatable, Sendable {
    public var process: Int32?
    public var sessionID: String
    /// The session's log file.
    public var log: String
    public var date: Date
    private var event: String
    private var asks: Bool

    public init?(hookInput: Data, date: Date) {
        guard let root = try? JSONSerialization.jsonObject(with: hookInput) as? [String: Any],
              let event = root["hook_event_name"] as? String, let sessionID = root["session_id"] as? String
        else { return nil }
        self.sessionID = sessionID
        self.event = event
        self.date = date
        log = root["transcript_path"] as? String ?? ""
        asks = Self.asks(root["last_assistant_message"] as? String ?? "")
    }

    /// True if a message ends by asking for something.
    static func asks(_ message: String) -> Bool {
        let ignored = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "*_`\"')"))
        let end = message.trimmingCharacters(in: ignored)
        return end.hasSuffix("?") || end.hasSuffix("？") || end.suffix(80).lowercased().contains("(yes/no")
    }

    /// Hooks do not tell when the user stopped Claude, answered a prompt in the terminal, or when
    /// a background task woke the session up, so the session's log fills those in.
    /// Nil once the session has ended.
    public func state(in session: AgentSession) -> AgentState? {
        if event == "SessionEnd" { return nil }
        let active = session.lastActivity ?? .distantPast
        if let stopped = session.interruptedAt, stopped > date, stopped >= active { return .done }
        switch event {
        case "PermissionRequest":
            return (session.lastToolResult ?? .distantPast) > date ? .working : .needsYou
        case "Stop":
            // The final message can reach the log a moment after the hook ran.
            if active > date.addingTimeInterval(2) { return .working }
            return asks ? .needsYou : .done
        default:
            return .working
        }
    }
}

/// A session that Claude Code has open, from the file that it keeps for each of its processes.
public struct OpenSession: Equatable, Sendable {
    public var process: Int32
    public var sessionID: String

    public init?(file: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: file) as? [String: Any],
              let process = root["pid"] as? Int, let process = Int32(exactly: process), process > 0,
              let sessionID = root["sessionId"] as? String, !sessionID.isEmpty
        else { return nil }
        self.process = process
        self.sessionID = sessionID
    }
}
