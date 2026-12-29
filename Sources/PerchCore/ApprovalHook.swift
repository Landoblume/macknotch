import Foundation

/// A Claude Code permission prompt, passed on by the script that Perch installs as a hook.
public struct ApprovalRequest: Equatable, Identifiable, Sendable {
    public var id: String
    public var sessionID: String
    public var folder: String
    public var tool: String
    /// Everything the tool was given: the whole command, then any other settings.
    public var detail: String
    /// The session's log file.
    public var log: String
    /// The tool's input as JSON, to find this request in the log.
    private var input: Data

    public var project: String { (folder as NSString).lastPathComponent }

    public init?(id: String, hookInput: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: hookInput) as? [String: Any],
              let tool = root["tool_name"] as? String else { return nil }
        self.id = id
        self.tool = tool
        sessionID = root["session_id"] as? String ?? ""
        folder = root["cwd"] as? String ?? ""
        log = root["transcript_path"] as? String ?? ""
        let input = root["tool_input"] as? [String: Any] ?? [:]
        self.input = Self.json(input)
        var rest = input
        let command = rest.removeValue(forKey: "command") as? String
        // Claude's own words about the command, and not part of what runs.
        if tool == "Bash" { rest["description"] = nil }
        if let command {
            detail = rest.isEmpty ? command : "\(command)\n\n\(Self.text(rest))"
        } else {
            detail = Self.text(input)
        }
    }

    private static func json(_ value: Any, _ options: JSONSerialization.WritingOptions = []) -> Data {
        (try? JSONSerialization.data(withJSONObject: value, options: options.union([.sortedKeys, .withoutEscapingSlashes])))
            ?? Data()
    }

    private static func text(_ value: [String: Any]) -> String {
        String(decoding: json(value, .prettyPrinted), as: UTF8.self)
    }

    /// Claude Code asks in the terminal too, and does not say when it was answered there. A
    /// result for this very tool use, logged after the request, tells. `log` is the end of the
    /// log, so its first line may be cut off.
    public func wasAnswered(after date: Date, log: String) -> Bool {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var uses: Set<String> = []
        for line in log.split(separator: "\n") {
            guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            else { continue }
            let time = (entry["timestamp"] as? String).flatMap(format.date(from:))
            for block in (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] {
                switch block["type"] as? String {
                case "tool_use" where block["name"] as? String == tool
                    && Self.json(block["input"] as? [String: Any] ?? [:]) == input:
                    if let id = block["id"] as? String { uses.insert(id) }
                case "tool_result":
                    if let time, time > date, let id = block["tool_use_id"] as? String, uses.contains(id) { return true }
                default: break
                }
            }
        }
        return false
    }

    /// What the hook prints. Both answers cover this one request only.
    public static func answer(allow: Bool) -> Data {
        let decision = allow
            ? #"{"behavior":"allow"}"# : #"{"behavior":"deny","message":"The user denied this in Perch."}"#
        return Data(
            #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":\#(decision)}}"#.utf8
        )
    }
}

/// Adds and removes the hook in Claude Code's own settings file, and leaves the rest of it alone.
public enum ApprovalHook {
    public static let timeout = 300
    /// What tells whether a session is at work, is done, or has ended.
    static let statusEvents = ["UserPromptSubmit", "Stop", "SessionEnd"]

    /// Keeps the last event of each session in a file named after its process. Prints nothing,
    /// because Claude would read it.
    public static func statusScript(folder: String) -> String {
        """
        #!/bin/sh
        # Installed by Perch. Tells the notch what each Claude Code session is doing.
        dir=\(quoted(folder))
        pid=$(cat "$dir/pid" 2>/dev/null) && kill -0 "$pid" 2>/dev/null || exit 0
        umask 077
        cat > "$dir/$PPID.$$" && mv "$dir/$PPID.$$" "$dir/$PPID.status"
        exit 0
        """ + "\n"
    }

    /// Waits for an answer from Perch. If Perch is not running, is closed, or gives no answer,
    /// it prints nothing, and Claude Code's usual prompt decides.
    public static func script(folder: String) -> String {
        """
        #!/bin/sh
        # Installed by Perch. Shows Claude Code's permission prompts in the notch.
        dir=\(quoted(folder))
        running() { pid=$(cat "$dir/pid" 2>/dev/null) && kill -0 "$pid" 2>/dev/null; }
        running || exit 0
        umask 077
        id="$$-$(date +%s)"
        trap 'rm -f "$dir/$id.tmp" "$dir/$id.request" "$dir/$id.answer"' EXIT
        trap 'exit 0' HUP INT TERM
        cat > "$dir/$id.tmp" || exit 0
        cp "$dir/$id.tmp" "$dir/$PPID.$$" && mv "$dir/$PPID.$$" "$dir/$PPID.status"
        mv "$dir/$id.tmp" "$dir/$id.request" || exit 0
        tries=0
        while [ "$tries" -lt \((timeout - 10) * 4) ]; do
            if [ -f "$dir/$id.answer" ]; then cat "$dir/$id.answer"; exit 0; fi
            # Perch removes the request when it was answered in the terminal.
            [ -f "$dir/$id.request" ] && kill -0 "$PPID" 2>/dev/null && running || exit 0
            sleep 0.25
            tries=$((tries + 1))
        done
        """ + "\n"
    }

    public static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public struct UnreadableSettings: Error {}

    public static func isInstalled(in settings: Data?, script path: String) -> Bool {
        isInstalled(in: settings, events: ["PermissionRequest"], path)
    }

    /// False for hooks from before Perch showed what sessions are doing.
    public static func showsStatus(in settings: Data?, script path: String) -> Bool {
        isInstalled(in: settings, events: statusEvents, path)
    }

    private static func isInstalled(in settings: Data?, events: [String], _ path: String) -> Bool {
        guard let root = try? object(settings) else { return false }
        return events.allSatisfy { entries(root, $0).contains { uses($0, path) } }
    }

    /// `settings` is nil when the file does not exist. Throws rather than replace a file it cannot read.
    public static func settings(
        _ settings: Data?, installing: Bool, script path: String, statusScript: String
    ) throws -> Data {
        var root = try object(settings)
        if let hooks = root["hooks"], !(hooks is [String: Any]) { throw UnreadableSettings() }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        func set(_ event: String, _ path: String, timeout: Int, matcher: String? = nil) throws {
            if let current = hooks[event], !(current is [[String: Any]]) { throw UnreadableSettings() }
            let old = entries(root, event)
            var list = old.filter { !uses($0, path) }
            if installing {
                var entry: [String: Any] = ["hooks": [
                    ["type": "command", "command": quoted(path), "timeout": timeout] as [String: Any],
                ]]
                entry["matcher"] = matcher
                list.append(entry)
            } else if list.count == old.count {
                return
            }
            hooks[event] = list.isEmpty ? nil : list
        }
        try set("PermissionRequest", path, timeout: timeout, matcher: "*")
        for event in statusEvents { try set(event, statusScript, timeout: 5) }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        return try JSONSerialization.data(
            withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
    }

    private static func object(_ data: Data?) throws -> [String: Any] {
        guard let data, !data.isEmpty else { return [:] }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UnreadableSettings()
        }
        return root
    }

    private static func entries(_ root: [String: Any], _ event: String) -> [[String: Any]] {
        (root["hooks"] as? [String: Any])?[event] as? [[String: Any]] ?? []
    }

    private static func uses(_ entry: [String: Any], _ path: String) -> Bool {
        (entry["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String) == quoted(path) }
    }
}
