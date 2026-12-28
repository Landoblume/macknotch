import Foundation

/// A color as plain numbers from 0 to 1, so it can be saved and tested without Mac UI code.
public struct ThemeColor: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// How bright the color looks, from 0 for black to 1 for white.
    var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// The same color, with only as much white as it needs to be easy to see on black.
    var readableOnBlack: ThemeColor {
        var color = self
        // 0.2 gives a contrast of 5 to 1.
        for step in 1...20 where color.luminance < 0.2 {
            let white = Double(step) / 20
            color = ThemeColor(
                red: red + (1 - red) * white, green: green + (1 - green) * white, blue: blue + (1 - blue) * white
            )
        }
        return color
    }
}

/// The colors of the notch and the module windows.
public struct Theme: Codable, Equatable, Sendable {
    public enum Style: String, Codable, CaseIterable, Identifiable, Sendable {
        case classic
        case ocean
        case forest
        case sunset
        case candy
        case grape
        case custom

        public var id: String { rawValue }

        public var title: String { localized(englishTitle) }

        private var englishTitle: String {
            switch self {
            case .classic: "Classic"
            case .ocean: "Ocean"
            case .forest: "Forest"
            case .sunset: "Sunset"
            case .candy: "Candy"
            case .grape: "Grape"
            case .custom: "Custom"
            }
        }
    }

    public var style: Style
    /// Kept while another style is on, so that going back to it brings the color back.
    public var custom: ThemeColor

    public init(style: Style = .classic, custom: ThemeColor = ThemeColor(red: 0.35, green: 0.85, blue: 0.8)) {
        self.style = style
        self.custom = custom
    }

    /// Nil for the classic black and white look.
    public var accent: ThemeColor? {
        switch style {
        case .classic: nil
        case .ocean: ThemeColor(red: 0.25, green: 0.68, blue: 1)
        case .forest: ThemeColor(red: 0.36, green: 0.83, blue: 0.5)
        case .sunset: ThemeColor(red: 1, green: 0.55, blue: 0.3)
        case .candy: ThemeColor(red: 1, green: 0.47, blue: 0.72)
        case .grape: ThemeColor(red: 0.7, green: 0.54, blue: 1)
        case .custom: custom.readableOnBlack
        }
    }
}
