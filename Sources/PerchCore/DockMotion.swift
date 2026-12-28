import Foundation

/// How the row of module icons moves.
public enum DockMotion {
    /// Room above the icons for the name of the one the pointer is on. Below them the pointer
    /// would cover it, and higher up a physical notch would.
    public static let labelHeight = 18.0

    /// Seconds an icon waits before it appears. They spread from the middle, where the notch is,
    /// and the last one starts at the same time however many there are.
    public static func delay(at index: Int, of count: Int) -> Double {
        guard count > 1 else { return 0 }
        let middle = Double(count - 1) / 2
        return abs(Double(index) - middle) / middle * 0.16
    }

    /// The hovered icon grows, and the ones beside it a little.
    public static func scale(at index: Int, hovered: Int?) -> Double {
        guard let hovered else { return 1 }
        switch abs(index - hovered) {
        case 0: return 1.3
        case 1: return 1.1
        default: return 1
        }
    }

    /// Where a label starts so that it is centered on its icon but stays inside the notch.
    public static func labelStart(center: Double, width: Double, available: Double, margin: Double = 8) -> Double {
        max(margin, min(center - width / 2, available - width - margin))
    }
}
