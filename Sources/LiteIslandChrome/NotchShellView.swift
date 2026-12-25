import SwiftUI

/// What the island on one display currently shows. Measurements come from `NotchShellView`.
@MainActor @Observable
final class NotchState {
    var display: DisplayGeometry
    var icons: [ClosedRange<CGFloat>] = []
    var isExpanded = false

    var leadingWidth: CGFloat = 0
    var trailingWidth: CGFloat = 0
    var contentHeight: CGFloat = 0

    init(display: DisplayGeometry) {
        self.display = display
    }

    var layout: NotchLayout {
        let collapsed = NotchLayout.collapsed(
            on: display, leading: leadingWidth, trailing: trailingWidth, icons: icons
        )
        guard isExpanded else { return collapsed }
        return .expanded(on: display, anchorX: collapsed.anchorX, contentHeight: contentHeight)
    }
}

extension Animation {
    /// Nil when the user asked for reduced motion.
    @MainActor static var islandExpand: Animation? { ifMotionAllowed(.spring(duration: 0.42, bounce: 0.18)) }
    @MainActor static var islandCollapse: Animation? { ifMotionAllowed(.spring(duration: 0.38, bounce: 0)) }

    @MainActor private static func ifMotionAllowed(_ animation: Animation) -> Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : animation
    }
}

private extension AnyTransition {
    /// Fades in a beat behind the growing shape and out well ahead of the shrinking one, so
    /// the content never rides the shape's edge.
    @MainActor static var islandContent: AnyTransition {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return .identity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: -6))
                .animation(.easeOut(duration: 0.22).delay(0.05)),
            removal: .opacity.animation(.easeOut(duration: 0.1))
        )
    }
}

/// Draws the island at the top center of its panel and measures the content placed in it.
struct NotchShellView<Collapsed: View, Expanded: View>: View {
    let state: NotchState
    let collapsedContent: (NotchWing) -> Collapsed
    let expandedContent: () -> Expanded
    /// Called with the layout the island is settling into, not with animation frames.
    let onLayoutChange: (NotchLayout) -> Void

    var body: some View {
        let layout = state.layout
        let shape = NotchShape(shoulder: layout.shoulder, cornerRadius: layout.cornerRadius)
        VStack(spacing: 0) {
            bar(layout)
            if state.isExpanded {
                expandedList
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        .background(.black)
        .clipShape(shape)
        .background(shape.fill(.black))
        .contentShape(Rectangle())
        .offset(x: layout.offsetX)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The notch is black in light mode too.
        .environment(\.colorScheme, .dark)
        .onChange(of: layout, initial: true) { onLayoutChange(layout) }
    }

    private func bar(_ layout: NotchLayout) -> some View {
        HStack(spacing: 0) {
            wing(.leading, width: layout.wingWidths?.leading)
            if layout.stacksWings {
                wing(.trailing, width: layout.wingWidths?.trailing)
            }
            Spacer(minLength: 0)
            if !layout.stacksWings {
                wing(.trailing, width: layout.wingWidths?.trailing)
            }
        }
        .frame(height: state.display.barHeight)
    }

    private func wing(_ side: NotchWing, width: CGFloat?) -> some View {
        collapsedContent(side)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { measured in
                withAnimation(.islandCollapse) {
                    switch side {
                    case .leading: state.leadingWidth = measured
                    case .trailing: state.trailingWidth = measured
                    }
                }
            }
            .padding(.horizontal, width == nil ? NotchLayout.expandedBarPadding : 0)
            .frame(width: width)
    }

    private var expandedList: some View {
        let limit = NotchLayout.maximumSize(on: state.display)
        return ScrollView {
            expandedContent()
                // The final width from the start, so text does not rewrap while expanding.
                .frame(width: limit.width)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { measured in
                    withAnimation(.islandExpand) { state.contentHeight = measured }
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: limit.width, height: min(state.contentHeight, limit.height - state.display.barHeight))
        .transition(.islandContent)
    }
}
