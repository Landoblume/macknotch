@testable import PerchCore
import XCTest

final class CommandTests: XCTestCase {
    private let all = NotchModule.allCases

    func testNothingTypedFindsNothing() {
        XCTAssertEqual(Command.matching("  ", modules: all), [])
    }

    func testStartOfATitleComesFirst() {
        XCTAssertEqual(Command.matching("ti", modules: all).first, .open(.timer))
        XCTAssertEqual(Command.matching("DASH", modules: all).first, .open(.dashboard))
        XCTAssertEqual(Command.matching("dark", modules: all).first, .action(.darkMode))
        // The start of "Tasks" beats the middle of another title.
        XCTAssertEqual(Command.matching("ta", modules: all).first, .open(.tasks))
    }

    func testMinutes() {
        for text in ["25", "25m", "25 min", "focus 25", "Timer 25 minutes"] {
            XCTAssertEqual(Command.matching(text, modules: all).first, .focus(minutes: 25), text)
        }
        for text in ["0", "91", "call 5 people", "2 3", "99999999999999999999"] { XCTAssertNil(Command.minutes(in: text), text) }
        XCTAssertFalse(Command.matching("25", modules: [.notes]).contains(.focus(minutes: 25)))
    }

    func testOtherTextIsATaskNoteOrQuestion() {
        XCTAssertEqual(
            Command.matching("Buy milk", modules: all), [.addTask("Buy milk"), .addNote("Buy milk"), .ask("Buy milk")]
        )
        XCTAssertEqual(Command.matching("What is Swift?", modules: all).first, .ask("What is Swift?"))
        XCTAssertEqual(Command.matching("Buy milk", modules: all, canAddTasks: false).first, .addNote("Buy milk"))
        XCTAssertEqual(Command.matching("Buy milk", modules: [.media]), [])
    }

    func testFirstWordChooses() {
        XCTAssertEqual(Command.matching("task Call Sam", modules: all), [.addTask("Call Sam")])
        XCTAssertEqual(Command.matching("note Idea", modules: all), [.addNote("Idea")])
        XCTAssertEqual(Command.matching("ask why", modules: all), [.ask("why")])
        XCTAssertEqual(Command.matching("task Call Sam", modules: [.notes]), [.addNote("task Call Sam")])
    }

    func testSessionsAndLimit() throws {
        let log = #"{"type":"assistant","cwd":"/me/app","aiTitle":"Fix the sign-in bug","message":{"content":"Hi"}}"#
        let session = try XCTUnwrap(AgentSession(id: "1.jsonl", log: log, updatedAt: Date()))
        XCTAssertEqual(Command.matching("sign", modules: all, sessions: [session]).first, .session(session))
        XCTAssertEqual(Command.matching("ti", modules: all, sessions: [session]).count, Command.limit)
    }

    func testStartWorkReplacesARunningTimer() {
        let now = Date()
        var timer = FocusTimer()
        timer.skip()
        timer.toggle(at: now)
        timer.startWork(minutes: 10, at: now)
        XCTAssertEqual(timer.session, .work)
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.remaining(at: now), 600)
    }
}
