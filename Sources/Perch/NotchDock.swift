import PerchCore
import SwiftUI

/// The row of module icons. Pointing at one shows its name right away.
struct NotchDock: View {
    let model: AppModel
    let state: NotchState
    @Namespace private var highlight
    @Environment(\.accent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        let modules = model.modules.visible
        let hoveredIndex = state.hovered.flatMap(modules.firstIndex)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(modules.enumerated()), id: \.element) { index, module in
                    icon(module, scale: reducesMotion ? 1 : DockMotion.scale(at: index, hovered: hoveredIndex))
                        .reveal(
                            after: DockMotion.delay(at: index, of: modules.count), from: CGSize(width: 0, height: -12)
                        )
                }
            }
            .padding(.horizontal, 14)
            .animation(reducesMotion ? nil : .spring(duration: 0.25, bounce: 0.2), value: model.modules.current)
            .animation(reducesMotion ? nil : .spring(duration: 0.2, bounce: 0.3), value: state.hovered)
        }
        // So that an icon that grows is not cut off at the top and bottom.
        .scrollClipDisabled()
        .frame(height: 26)
    }

    private func icon(_ module: NotchModule, scale: Double) -> some View {
        let isCurrent = module == model.modules.current
        return Button { model.modules.select(module) } label: {
            Image(systemName: module.symbolName)
                .scaleEffect(scale)
                .frame(width: 32, height: 26)
                .background {
                    if isCurrent {
                        Capsule().fill((accent ?? .white).opacity(accent == nil ? 0.2 : 0.35))
                            .matchedGeometryEffect(id: "current", in: highlight)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(isCurrent || module == state.hovered ? 1 : 0.6))
        .onHover { isInside in
            if isInside {
                state.hovered = module
            } else if state.hovered == module {
                state.hovered = nil
            }
        }
        .anchorPreference(key: IconBounds.self, value: .bounds) { [module: $0] }
        .accessibilityLabel(module.title)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

struct IconBounds: PreferenceKey {
    static let defaultValue: [NotchModule: Anchor<CGRect>] = [:]

    static func reduce(value: inout [NotchModule: Anchor<CGRect>], nextValue: () -> [NotchModule: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// The name of the icon the pointer is on, just below it.
struct DockLabel: View {
    let module: NotchModule
    let icon: CGRect
    @Environment(\.accent) private var accent

    var body: some View {
        LabelPlacement(icon: icon) {
            Text(module.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.black)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(accent ?? .white, in: Capsule())
                .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
        }
        .allowsHitTesting(false)
        // The icon already says its name to VoiceOver.
        .accessibilityHidden(true)
    }
}

private struct LabelPlacement: Layout {
    let icon: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for label in subviews {
            let start = DockMotion.labelStart(
                center: icon.midX, width: label.sizeThatFits(.unspecified).width, available: bounds.width
            )
            label.place(at: CGPoint(x: bounds.minX + start, y: bounds.minY + icon.maxY + 5), proposal: .unspecified)
        }
    }
}
