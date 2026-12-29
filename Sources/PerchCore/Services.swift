import Foundation

/// A connected Bluetooth device, read from `system_profiler SPBluetoothDataType -json`.
public struct BluetoothDevice: Equatable, Identifiable, Sendable {
    public struct Battery: Equatable, Sendable {
        public var part: String
        public var percent: Int
    }

    public var name: String
    public var kind: String
    public var batteries: [Battery]
    public var id: String { name }

    public var symbolName: String {
        let text = "\(kind) \(name)".lowercased()
        if text.contains("airpods") { return "airpods" }
        if text.contains("head") { return "headphones" }
        if text.contains("keyboard") { return "keyboard" }
        if text.contains("mouse") { return "computermouse" }
        if text.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if text.contains("speaker") { return "hifispeaker" }
        if text.contains("gamepad") || text.contains("controller") { return "gamecontroller" }
        return "dot.radiowaves.left.and.right"
    }

    public static func parse(_ data: Data) -> [BluetoothDevice] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        let parts = [
            ("", "device_batteryLevelMain"), ("Left", "device_batteryLevelLeft"),
            ("Right", "device_batteryLevelRight"), ("Case", "device_batteryLevelCase"),
        ]
        return sections
            .flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }
            .flatMap { entry in
                entry.compactMap { name, value -> BluetoothDevice? in
                    guard let details = value as? [String: Any] else { return nil }
                    let batteries = parts.compactMap { part, key -> Battery? in
                        let digits = (details[key] as? String)?.filter(\.isNumber)
                        return digits.flatMap { Int($0) }.map { Battery(part: part, percent: $0) }
                    }
                    return BluetoothDevice(
                        name: name, kind: details["device_minorType"] as? String ?? "", batteries: batteries
                    )
                }
            }
            .sorted { $0.name < $1.name }
    }
}

/// A Claude Code session, read from the end of its log in `~/.claude/projects`.
public struct AgentSession: Equatable, Identifiable, Sendable {
    public var id: String
    public var folder: String
    /// Claude Code finds a session only from here, even if it has moved to another folder since.
    public var startFolder: String
    public var lastMessage: String
    public var updatedAt: Date
    /// The name Claude Code or the user gave it.
    public var title: String?
    public var branch: String?
    /// Nil if Perch has not heard from it, because its hooks are off or it has ended.
    public var state: AgentState?
    /// The Claude Code process, while it runs and Perch hears from it.
    public var process: Int32?
    /// When Claude last wrote something or used a tool.
    var lastActivity: Date?
    var lastToolResult: Date?
    /// When the user last stopped Claude.
    var interruptedAt: Date?

    public var project: String { (folder as NSString).lastPathComponent }
    /// The log is named after the session.
    public var sessionID: String { (id as NSString).deletingPathExtension }

    /// `start` and `log` are the two ends of the log. They may be cut off partway through a
    /// line, so lines that do not parse are skipped.
    public init?(id: String, start: String = "", log: String, updatedAt: Date) {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var folder: String?
        var message: String?
        var customTitle: String?
        var aiTitle: String?
        for line in log.split(separator: "\n").reversed() {
            guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            else { continue }
            folder = folder ?? entry["cwd"] as? String
            branch = branch ?? entry["gitBranch"] as? String
            customTitle = customTitle ?? entry["customTitle"] as? String
            aiTitle = aiTitle ?? entry["aiTitle"] as? String
            let type = entry["type"] as? String
            guard type == "assistant" || type == "user" else { continue }
            let content = entry["message"] as? [String: Any]
            let text = Self.text(of: content)
            let time = (entry["timestamp"] as? String).flatMap(format.date(from:))
            let isInterruption = type == "user" && text?.hasPrefix("[Request interrupted by user") == true
            let hasResult = (content?["content"] as? [[String: Any]] ?? []).contains { $0["type"] as? String == "tool_result" }
            if isInterruption { interruptedAt = interruptedAt ?? time }
            if hasResult { lastToolResult = lastToolResult ?? time }
            if type == "assistant" || hasResult { lastActivity = lastActivity ?? time }
            // Claude Code logs its own notes, such as <task-notification>, as if the user wrote them.
            if type == "assistant" || !(isInterruption || text?.hasPrefix("<") == true) { message = message ?? text }
        }
        guard let folder else { return nil }
        self.id = id
        self.folder = folder
        startFolder = start.split(separator: "\n").lazy.compactMap { line in
            (try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])?["cwd"] as? String
        }.first ?? folder
        self.lastMessage = message ?? ""
        self.updatedAt = updatedAt
        title = customTitle ?? aiTitle
        // What Claude Code logs outside a repository, or without a branch.
        if branch == "" || branch == "HEAD" { branch = nil }
    }

    /// The sessions that wait for the user first, then the ones at work, each newest first.
    public static func inOrder(_ sessions: [AgentSession]) -> [AgentSession] {
        sessions.sorted {
            let (a, b) = ($0.state ?? .done, $1.state ?? .done)
            return a == b ? $0.updatedAt > $1.updatedAt : a < b
        }
    }

    private static func text(of message: [String: Any]?) -> String? {
        if let text = message?["content"] as? String { return text }
        for block in (message?["content"] as? [[String: Any]] ?? []).reversed() {
            if let text = block["text"] as? String, !text.isEmpty { return text }
            if block["type"] as? String == "tool_use", let name = block["name"] as? String { return localized("Using %@", name) }
        }
        return nil
    }
}
