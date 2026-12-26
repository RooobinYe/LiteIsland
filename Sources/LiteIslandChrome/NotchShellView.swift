import SwiftUI

/// What the island on one display currently shows. Measurements come from `NotchShellView`.
@MainActor @Observable
final class NotchState {
    enum Mode {
        case collapsed
        /// Opened by the user.
        case expanded
        /// Opened by itself for a moment.
        case notice
    }

    var display: DisplayGeometry
    var icons: [ClosedRange<CGFloat>] = []
    var mode = Mode.collapsed

    var collapsedWidth: CGFloat = 0
    var contentHeight: CGFloat = 0

    init(display: DisplayGeometry) {
        self.display = display
    }

    var isExpanded: Bool { mode != .collapsed }

    var collapsedLayout: NotchLayout {
        .collapsed(on: display, contentWidth: collapsedWidth, icons: icons)
    }

    var layout: NotchLayout {
        guard isExpanded else { return collapsedLayout }
        return .expanded(on: display, anchorX: collapsedLayout.anchorX, contentHeight: contentHeight)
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
struct NotchShellView<Collapsed: View, Expanded: View, Notice: View, Backdrop: View>: View {
    let state: NotchState
    let collapsedContent: () -> Collapsed
    let expandedContent: () -> Expanded
    let noticeContent: () -> Notice
    /// Fills the open island behind its content, including the bar, whose height it receives.
    let backdrop: (CGFloat) -> Backdrop
    /// Called with the layout the island is settling into, not with animation frames.
    let onLayoutChange: (NotchLayout) -> Void

    var body: some View {
        let layout = state.layout
        VStack(spacing: 0) {
            bar(padding: layout.barPadding)
            // Overlapping, because one can turn into the other.
            ZStack(alignment: .top) {
                switch state.mode {
                case .collapsed: EmptyView()
                case .expanded: opened(expandedContent())
                case .notice: opened(noticeContent())
                }
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        .background {
            if state.isExpanded { backdrop(state.display.barHeight).transition(.islandContent) }
        }
        .clipShape(layout.shape)
        // The only black layer. A second one, even of the same shape, doubles the antialiased
        // edge pixels, which makes the curves look jagged.
        .background(layout.shape.fill(.black))
        .contentShape(Rectangle())
        .offset(x: layout.offsetX)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The notch is black in light mode too.
        .environment(\.colorScheme, .dark)
        .onChange(of: layout, initial: true) { onLayoutChange(layout) }
    }

    private func bar(padding: CGFloat) -> some View {
        // The stack exists even while its content is empty, so the bar keeps its height and the
        // width is measured as zero.
        HStack(spacing: 0) { collapsedContent() }
            .fixedSize()
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { measured in
                withAnimation(.islandCollapse) { state.collapsedWidth = measured }
            }
            .padding(.leading, padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: state.display.barHeight)
    }

    private func opened(_ content: some View) -> some View {
        let limit = NotchLayout.maximumSize(on: state.display)
        return ScrollView {
            content
                // The final width from the start, so text does not rewrap while expanding.
                .frame(width: limit.width)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { measured in
                    withAnimation(.islandExpand) { state.contentHeight = measured }
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        // Permanent scroll bars take up width, which shifts the content. `.hidden` does not prevent it.
        .scrollIndicators(.never)
        .frame(width: limit.width, height: min(state.contentHeight, limit.height - state.display.barHeight))
        .transition(.islandContent)
    }
}
