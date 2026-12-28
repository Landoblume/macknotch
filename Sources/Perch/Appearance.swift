import AppKit
import PerchCore
import SwiftUI

extension ThemeColor {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    init?(_ color: Color) {
        guard let color = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
    }
}

private struct AccentKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

private struct AnimatesContentKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// The theme's color, or nil for the classic look, where each view keeps its own.
    var accent: Color? {
        get { self[AccentKey.self] }
        set { self[AccentKey.self] = newValue }
    }

    /// Off while drawing sample pictures.
    var animatesContent: Bool {
        get { self[AnimatesContentKey.self] }
        set { self[AnimatesContentKey.self] = newValue }
    }
}

extension View {
    func theme(_ theme: Theme) -> some View {
        environment(\.accent, theme.accent?.color).tint(theme.accent?.color)
    }

    /// Slides the view into place when it first appears, after a short wait.
    func reveal(after delay: Double = 0, from offset: CGSize = CGSize(width: 0, height: 10)) -> some View {
        modifier(Reveal(delay: delay, offset: offset))
    }
}

private struct Reveal: ViewModifier {
    let delay: Double
    let offset: CGSize
    @State private var hasAppeared = false
    @Environment(\.animatesContent) private var animatesContent
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        let isShown = hasAppeared || !animatesContent || reducesMotion
        content
            .scaleEffect(isShown ? 1 : 0.94)
            .offset(isShown ? .zero : offset)
            .opacity(isShown ? 1 : 0)
            .onAppear {
                withAnimation(.spring(duration: 0.3, bounce: 0.2).delay(delay)) { hasAppeared = true }
            }
    }
}

/// Black at the top, so that it blends in with a physical notch, with a glow of the theme's color below.
struct ThemeGlow: View {
    @Environment(\.accent) private var accent

    var body: some View {
        if let accent {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.15), .init(color: accent.opacity(0.08), location: 0.6),
                    .init(color: accent.opacity(0.26), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }
}

/// The colors to choose from in Settings.
struct ThemePicker: View {
    @Binding var theme: Theme

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Theme.Style.allCases) { style in swatch(style) }
        }
        if theme.style == .custom {
            ColorPicker("Color", selection: Binding(
                get: { theme.custom.color },
                set: { if let color = ThemeColor($0) { theme.custom = color } }
            ), supportsOpacity: false)
        }
    }

    private func swatch(_ style: Theme.Style) -> some View {
        let isCurrent = style == theme.style
        let accent = Theme(style: style, custom: theme.custom).accent?.color ?? .white
        return Button { theme.style = style } label: {
            VStack(spacing: 5) {
                Circle()
                    .fill(LinearGradient(colors: [.black, accent], startPoint: .top, endPoint: .bottom))
                    .overlay {
                        if style == .custom {
                            Image(systemName: "eyedropper").font(.caption).foregroundStyle(.white).shadow(radius: 1)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .padding(3)
                    .overlay(Circle().strokeBorder(isCurrent ? Color.accentColor : .clear, lineWidth: 2))
                Text(style.title)
                    .font(.caption)
                    .foregroundStyle(isCurrent ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.title)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
