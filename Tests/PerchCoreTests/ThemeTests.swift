@testable import PerchCore
import XCTest

final class ThemeTests: XCTestCase {
    func testEveryAccentIsReadableOnBlack() {
        for style in Theme.Style.allCases {
            for custom in [ThemeColor(red: 0, green: 0, blue: 0), ThemeColor(red: 0, green: 0, blue: 1)] {
                guard let accent = Theme(style: style, custom: custom).accent else { continue }
                XCTAssertGreaterThanOrEqual(accent.luminance, 0.2, "\(style)")
                XCTAssertLessThanOrEqual(max(accent.red, accent.green, accent.blue), 1)
            }
        }
        XCTAssertNil(Theme().accent)
    }

    func testBrightCustomColorStaysAsChosen() {
        let color = ThemeColor(red: 0.9, green: 0.8, blue: 0.1)
        XCTAssertEqual(Theme(style: .custom, custom: color).accent, color)
    }

    func testThemeSurvivesSaving() throws {
        let theme = Theme(style: .custom, custom: ThemeColor(red: 0.1, green: 0.2, blue: 0.3))
        XCTAssertEqual(try JSONDecoder().decode(Theme.self, from: JSONEncoder().encode(theme)), theme)
    }

    func testIconsSpreadFromTheMiddle() {
        XCTAssertEqual(DockMotion.delay(at: 0, of: 1), 0)
        XCTAssertEqual(DockMotion.delay(at: 2, of: 5), 0)
        XCTAssertEqual(DockMotion.delay(at: 0, of: 5), DockMotion.delay(at: 4, of: 5))
        XCTAssertEqual(DockMotion.delay(at: 0, of: 20), DockMotion.delay(at: 0, of: 3), accuracy: 0.001)
        XCTAssertLessThan(DockMotion.delay(at: 1, of: 5), DockMotion.delay(at: 0, of: 5))
    }

    func testHoveredIconGrowsMost() {
        XCTAssertEqual(DockMotion.scale(at: 3, hovered: nil), 1)
        XCTAssertGreaterThan(DockMotion.scale(at: 3, hovered: 3), DockMotion.scale(at: 2, hovered: 3))
        XCTAssertEqual(DockMotion.scale(at: 0, hovered: 3), 1)
    }

    func testLabelStaysInside() {
        XCTAssertEqual(DockMotion.labelStart(center: 100, width: 40, available: 720), 80)
        XCTAssertEqual(DockMotion.labelStart(center: 20, width: 90, available: 720), 8)
        XCTAssertEqual(DockMotion.labelStart(center: 700, width: 90, available: 720), 622)
    }

    func testStrongestColorOfACover() throws {
        let gray = ThemeColor(red: 0.5, green: 0.5, blue: 0.5)
        let red = ThemeColor(red: 0.9, green: 0.1, blue: 0.1)
        let blue = ThemeColor(red: 0.1, green: 0.2, blue: 0.9)
        let found = try XCTUnwrap(ThemeColor(strongestIn: [gray, gray, gray, red, red, blue]))
        XCTAssertEqual(found.red, 0.9, accuracy: 0.001)
        XCTAssertEqual(found.blue, 0.1, accuracy: 0.001)
        XCTAssertNil(ThemeColor(strongestIn: [gray, gray]))
        XCTAssertNil(ThemeColor(strongestIn: []))
    }

    func testStrongestColorJoinsBothSidesOfRed() throws {
        let found = try XCTUnwrap(ThemeColor(strongestIn: [
            ThemeColor(red: 0.9, green: 0.1, blue: 0.12), ThemeColor(red: 0.9, green: 0.12, blue: 0.1),
        ]))
        XCTAssertEqual(found.red, 0.9, accuracy: 0.001)
        XCTAssertEqual(found.green, found.blue, accuracy: 0.001)
    }
}
