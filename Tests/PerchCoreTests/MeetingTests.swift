import Foundation
import XCTest
@testable import PerchCore

final class MeetingTests: XCTestCase {
    private func link(_ texts: String?...) -> String? { MeetingLink.find(in: texts)?.absoluteString }

    func testFindsTeamsInOutlookInvitation() {
        let join = "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc%40thread.v2/0?context=%7b%22Tid%22%3a%221%22%7d"
        let notes = """
        Hi all, agenda: https://example.com/agenda.
        ________________
        Microsoft Teams Need help?<https://aka.ms/JoinTeamsMeeting?omkt=en-US>
        Join the meeting now<\(join)>
        Dial in by phone https://dialin.teams.microsoft.com/123?id=4
        For organizers: Meeting options<https://teams.microsoft.com/meetingOptions/?a=1>
        """
        XCTAssertEqual(link(nil, "Microsoft Teams Meeting", notes), join)
        XCTAssertEqual(link("https://teams.microsoft.com/meet/21234?p=Ab1"), "https://teams.microsoft.com/meet/21234?p=Ab1")
    }

    func testUnwrapsSafeLinks() {
        let safe = "https://nam02.safelinks.protection.outlook.com/ap/t-59584e83/?url="
        XCTAssertEqual(
            link(safe + "https%3A%2F%2Fteams.microsoft.com%2Fl%2Fmeetup-join%2F19%253ameeting%2F0&amp;data=05%7C02&reserved=0"),
            "https://teams.microsoft.com/l/meetup-join/19%3ameeting/0"
        )
        XCTAssertNil(link(safe + "https%3A%2F%2Fevil.example%2Fmeet%2F1&data=1"))
    }

    func testFindsOtherServices() {
        XCTAssertEqual(link("Join (https://acme.zoom.us/j/123?pwd=x)."), "https://acme.zoom.us/j/123?pwd=x")
        XCTAssertEqual(link("https://zoom.us/u/abc and https://zoom.us/j/9"), "https://zoom.us/j/9")
        XCTAssertEqual(link("https://meet.google.com/abc-defg-hij"), "https://meet.google.com/abc-defg-hij")
        XCTAssertEqual(link("https://acme.webex.com/acme/j.php?MTID=m1"), "https://acme.webex.com/acme/j.php?MTID=m1")
    }

    func testStopsWhereTextFollowsWithoutSpace() {
        for text in [
            "参加: https://zoom.us/j/123。", "https://zoom.us/j/123を開く", "[https://zoom.us/j/123](https://zoom.us/j/123)",
            "[Join](https://zoom.us/j/123), or call", "'https://zoom.us/j/123'", "**https://zoom.us/j/123**",
        ] {
            XCTAssertEqual(link(text), "https://zoom.us/j/123", text)
        }
    }

    func testIgnoresLookalikes() {
        for text in [
            "https://teams.microsoft.com.evil.example/meet/1", "https://evilzoom.us/j/1", "http://zoom.us/j/1",
            "https://zoom.us@evil.example/j/1", "https://user@zoom.us/j/1", "https://evil.example/?u=https://zoom.us/j/1",
            "https://meet.google.com/landing", "https://zoom.us/j/", "no link", "",
        ] {
            XCTAssertNil(link(text), text)
        }
    }

    func testMeetingStaysInNotchForLateJoiners() {
        let now = Date(timeIntervalSince1970: 1_767_650_400)
        func shows(_ minutes: Double, online: Bool) -> Bool {
            let event = AgendaEvent(
                id: "a", title: "a", start: now + minutes * 60, end: now + minutes * 60 + 1800,
                joinURL: online ? URL(string: "https://zoom.us/j/1") : nil
            )
            return LiveActivity.current(notice: nil, timer: nil, events: [event], media: nil, now: now) == .event(event)
        }
        XCTAssertTrue(shows(9, online: true))
        XCTAssertFalse(shows(11, online: true))
        XCTAssertTrue(shows(-4, online: true))
        XCTAssertFalse(shows(-6, online: true))
        XCTAssertFalse(shows(-1, online: false))
    }

    private let now = Date(timeIntervalSince1970: 1_767_650_400)

    private func event(_ id: String, in minutes: Double, online: Bool = false) -> AgendaEvent {
        let start = now + minutes * 60
        return AgendaEvent(
            id: id, title: id, start: start, end: start + 3600,
            joinURL: online ? URL(string: "https://zoom.us/j/1") : nil
        )
    }

    func testStartedMeetingMakesWayForNextEvent() {
        let started = event("started", in: -3, online: true)
        XCTAssertEqual(LiveActivity.dueEvent(in: [started, event("next", in: 2)], now: now)?.id, "next")
        XCTAssertEqual(LiveActivity.dueEvent(in: [started, event("next", in: 9)], now: now)?.id, "started")
    }

    func testDueEventAlwaysHasAPlace() {
        let running = (1...4).map { event("running \($0)", in: Double($0) - 50) }
        let due = event("due", in: 5, online: true)
        let listed = Agenda.upcoming(running + [due], now: now, limit: 4, due: due).map(\.id)
        XCTAssertEqual(listed, ["running 1", "running 2", "running 3", "due"])
        XCTAssertEqual(Agenda.upcoming(running + [due], now: now, limit: 1, due: due), [due])
        XCTAssertEqual(Agenda.upcoming([due], now: now, limit: 4, due: due), [due])
        XCTAssertEqual(Agenda.upcoming(running, now: now, limit: 1, due: nil).map(\.id), ["running 1"])
    }

    func testCopiesOfOneMeetingShareAKey() {
        XCTAssertEqual(event("work", in: 5, online: true).meetingKey, event("shared", in: 5, online: true).meetingKey)
        XCTAssertNotEqual(event("a", in: 5, online: true).meetingKey, event("a", in: 65, online: true).meetingKey)
        XCTAssertNil(event("a", in: 5).meetingKey)
    }
}
