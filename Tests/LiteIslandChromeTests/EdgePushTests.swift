import CoreGraphics
import SwiftUI
import Testing
@testable import LiteIslandChrome

@Suite("EdgePushDetector")
struct EdgePushDetectorTests {
    /// Feeds movements as (distance from the edge, upward delta) and returns each verdict.
    private func verdicts(_ movements: [(CGFloat, CGFloat)]) -> [Bool] {
        var push = EdgePushDetector()
        return movements.map { push.pointerMoved(distanceFromEdge: $0.0, upwardDelta: $0.1) }
    }

    @Test("opens on a flick that ends at the edge")
    func flick() {
        #expect(verdicts([(20, 30), (0, 20)]) == [false, true])
    }

    @Test("needs continued pushing after a slow approach")
    func slowPush() {
        #expect(verdicts([(1, 3), (0, 3), (0, 3)]) == [false, false, true])
    }

    @Test("ignores passing through and sliding along the edge")
    func passingThrough() {
        #expect(verdicts([(10, 50), (3, 50)]) == [false, false])
        #expect(!verdicts(Array(repeating: (0, 0), count: 50)).contains(true))
    }

    @Test("starts over after leaving the edge")
    func leavingResets() {
        #expect(verdicts([(0, 6), (5, -5), (0, 6)]) == [false, false, false])
    }
}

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

    @Test("expands on a push and collapses shortly after the pointer leaves")
    func pushAndLeave() async throws {
        panel.pointerMoved(to: CGPoint(x: 756, y: 960), upwardDelta: 40)
        #expect(!panel.state.isExpanded)
        panel.pointerMoved(to: CGPoint(x: 756, y: 982), upwardDelta: 40)
        #expect(panel.state.isExpanded)

        panel.pointerExited()
        #expect(panel.state.isExpanded)
        try await Task.sleep(for: .milliseconds(600))
        #expect(!panel.state.isExpanded)
    }

    @Test("stays open when the pointer slips off and straight back")
    func slipOff() async throws {
        panel.expand()
        panel.pointerExited()
        panel.pointerMoved(to: CGPoint(x: 756, y: 900), upwardDelta: 0)
        try await Task.sleep(for: .milliseconds(600))
        #expect(panel.state.isExpanded)
    }
}
