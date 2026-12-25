import CoreGraphics
import SwiftUI
import Testing
@testable import LiteIslandChrome

/// Exercises the panel's behavior without ordering its window on screen.
@MainActor
@Suite("NotchPanel")
struct NotchPanelTests {
    private let panel = NotchPanel(
        display: DisplayGeometry(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982), barHeight: 32, notch: 663.5...848.5
        ),
        pointerLocation: { CGPoint(x: 756, y: 982) },
        collapsedContent: { _ in EmptyView() },
        expandedContent: { EmptyView() }
    )

    @Test("expands on reaching the edge and collapses as soon as the pointer leaves")
    func pushAndLeave() {
        panel.pointerMoved(to: CGPoint(x: 756, y: 960))
        #expect(!panel.state.isExpanded)
        panel.pointerMoved(to: CGPoint(x: 756, y: 982))
        #expect(panel.state.isExpanded)

        panel.pointerExited()
        #expect(!panel.state.isExpanded)
    }

    @Test("stays closed while a pointer already at the edge slides along it")
    func slidingAlongEdge() {
        panel.pointerMoved(to: CGPoint(x: 756, y: 982))
        panel.collapse()
        panel.pointerMoved(to: CGPoint(x: 760, y: 981.5))
        #expect(!panel.state.isExpanded)
        // Leaving the edge and coming back is a new push.
        panel.pointerMoved(to: CGPoint(x: 760, y: 970))
        panel.pointerMoved(to: CGPoint(x: 760, y: 982))
        #expect(panel.state.isExpanded)
    }

    @Test("stays open while the pointer moves around inside")
    func movingInside() async throws {
        panel.pointerMoved(to: CGPoint(x: 756, y: 982))
        // Expanding replaces the tracking area under the pointer, which must not count as leaving.
        try await Task.sleep(for: .milliseconds(600))
        panel.pointerMoved(to: CGPoint(x: 700, y: 900))
        #expect(panel.state.isExpanded)
    }
}
