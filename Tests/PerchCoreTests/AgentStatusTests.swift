import XCTest
@testable import PerchCore

final class AgentStatusTests: XCTestCase {
    /// 15:00:00 on the day of the logs below.
    private let date = ISO8601DateFormatter().date(from: "2026-12-27T15:00:00Z")!

    private func session(_ lines: String...) throws -> AgentSession {
        let log = ([#"{"type":"system","cwd":"/Users/me/app"}"#] + lines).joined(separator: "\n")
        return try XCTUnwrap(AgentSession(id: "s.jsonl", log: log, updatedAt: date))
    }

    private func state(_ event: String, _ message: String = "", in session: AgentSession) throws -> AgentState? {
        let input = ["hook_event_name": event, "session_id": "s", "last_assistant_message": message]
        return try XCTUnwrap(AgentStatus(hookInput: JSONEncoder().encode(input), date: date)).state(in: session)
    }

    private func assistant(_ time: String) -> String {
        #"{"type":"assistant","timestamp":"2026-12-27T\#(time)Z","message":{"content":[{"type":"text","text":"Hi"}]}}"#
    }
    private func result(_ time: String) -> String {
        #"{"type":"user","timestamp":"2026-12-27T\#(time)Z","message":{"content":[{"type":"tool_result","tool_use_id":"a"}]}}"#
    }
    private func stopped(_ time: String) -> String {
        #"{"type":"user","timestamp":"2026-12-27T\#(time)Z","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#
    }

    func testFollowsATurn() throws {
        let quiet = try session(assistant("14:59:59.900"))
        XCTAssertEqual(try state("UserPromptSubmit", in: quiet), .working)
        XCTAssertEqual(try state("Stop", "All done.", in: quiet), .done)
        XCTAssertEqual(try state("Stop", "Should I push it?", in: quiet), .needsYou)
        XCTAssertNil(try state("SessionEnd", in: quiet))
        XCTAssertNil(AgentStatus(hookInput: Data("{}".utf8), date: date))
    }

    func testReadsAnOpenSession() {
        let open = OpenSession(file: Data(#"{"pid":39751,"sessionId":"78ea","cwd":"/Users/me/app","status":"idle"}"#.utf8))
        XCTAssertEqual(open?.process, 39751)
        XCTAssertEqual(open?.sessionID, "78ea")
        for text in ["", "{}", #"{"pid":0,"sessionId":"a"}"#, #"{"pid":7}"#, #"{"pid":"7","sessionId":"a"}"#] {
            XCTAssertNil(OpenSession(file: Data(text.utf8)), text)
        }
    }

    func testFindsQuestions() {
        for text in ["Push it?", "**Push it?**\n", "Approve this? (yes/no)", "進めますか？"] {
            XCTAssertTrue(AgentStatus.asks(text), text)
        }
        for text in ["", "Why did it fail? A typo. Fixed now.", "Done."] { XCTAssertFalse(AgentStatus.asks(text), text) }
    }

    func testPromptAnsweredInTerminal() throws {
        XCTAssertEqual(try state("PermissionRequest", in: session(result("14:59:00.000"))), .needsYou)
        XCTAssertEqual(try state("PermissionRequest", in: session(result("15:00:09.000"))), .working)
    }

    func testStoppedByTheUser() throws {
        XCTAssertEqual(try state("UserPromptSubmit", in: session(assistant("15:00:03.000"), stopped("15:00:04.000"))), .done)
        XCTAssertEqual(try state("PermissionRequest", in: session(result("15:00:04.000"), stopped("15:00:04.000"))), .done)
        // Stopped before this turn.
        XCTAssertEqual(try state("UserPromptSubmit", in: session(stopped("14:59:00.000"))), .working)
    }

    func testWokenByABackgroundTask() throws {
        XCTAssertEqual(try state("Stop", "Ready?", in: session(assistant("15:00:01.000"))), .needsYou)
        XCTAssertEqual(try state("Stop", "Ready?", in: session(assistant("15:01:00.000"))), .working)
    }

    func testNamesAndSkipsNotes() throws {
        let note = #"{"type":"user","gitBranch":"fix","message":{"content":"<task-notification>x"}}"#
        var found = try session(#"{"aiTitle":"Old"}"#, #"{"aiTitle":"New"}"#, assistant("15:00:00.000"), note)
        XCTAssertEqual(found.title, "New")
        XCTAssertEqual(found.branch, "fix")
        XCTAssertEqual(found.lastMessage, "Hi")
        found = try session(#"{"customTitle":"Mine"}"#, #"{"aiTitle":"New"}"#, #"{"gitBranch":"HEAD"}"#)
        XCTAssertEqual(found.title, "Mine")
        XCTAssertNil(found.branch)
    }

    func testOrder() throws {
        var sessions = try (0..<4).map { _ in try session() }
        let states: [AgentState?] = [nil, .done, .working, .needsYou]
        for (index, state) in states.enumerated() {
            sessions[index].state = state
            sessions[index].updatedAt = date.addingTimeInterval(-Double(index))
        }
        XCTAssertEqual(AgentSession.inOrder(sessions).map(\.state), [.needsYou, .working, nil, .done])
    }

    /// Runs the real script, as Claude Code would.
    func testScriptKeepsTheLastEvent() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("perch it's \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = folder.appendingPathComponent("hook.sh")
        try ApprovalHook.statusScript(folder: folder.path).write(to: script, atomically: true, encoding: .utf8)
        func run(_ text: String) throws -> Data {
            let process = Process(), input = Pipe(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [script.path]
            process.standardInput = input
            process.standardOutput = output
            try process.run()
            try? input.fileHandleForWriting.write(contentsOf: Data(text.utf8))
            try? input.fileHandleForWriting.close()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
            return output.fileHandleForReading.readDataToEndOfFile()
        }
        let process = "\(ProcessInfo.processInfo.processIdentifier)"
        let status = folder.appendingPathComponent("\(process).status")

        // Perch is not running.
        XCTAssertEqual(try run("a"), Data())
        XCTAssertFalse(FileManager.default.fileExists(atPath: status.path))

        try process.write(to: folder.appendingPathComponent("pid"), atomically: true, encoding: .utf8)
        XCTAssertEqual(try run("a"), Data())
        XCTAssertEqual(try run("b"), Data())
        XCTAssertEqual(try String(contentsOf: status, encoding: .utf8), "b")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 3)
    }

    func testClosedNotch() {
        let activity = LiveActivity.current(notice: nil, timer: nil, events: [], waiting: 2, media: nil, now: date)
        XCTAssertEqual(activity, .waiting(2))
    }
}
