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
        collapsedContent: { EmptyView() },
        expandedContent: { EmptyView() }, noticeContent: { EmptyView() }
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

    /// The notch spans 663.5...848.5; 36 points of content widen the island by 64 to the left.
    @Test("opens exactly across the visible width of the collapsed island", arguments: [
        (0, 663, false), (0, 664, true), (0, 848, true), (0, 849, false),
        (36, 599, false), (36, 600, true), (36, 848, true), (36, 849, false),
    ] as [(CGFloat, CGFloat, Bool)])
    func triggerWidth(contentWidth: CGFloat, x: CGFloat, opens: Bool) {
        panel.state.collapsedWidth = contentWidth
        panel.pointerMoved(to: CGPoint(x: x, y: 982))
        #expect(panel.state.isExpanded == opens)
    }

    @Test("ignores pointer events that SwiftUI tracks across the entire panel")
    func forwardedEvents() throws {
        let event = try #require(NSEvent.mouseEvent(
            with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 0, clickCount: 0, pressure: 0
        ))
        // Unhandled events travel from the hosting view up to the panel's content view.
        try #require(panel.contentView.subviews.first).mouseMoved(with: event)
        #expect(!panel.state.isExpanded)
    }

    @Test("shrinks back to the bare notch when the collapsed content becomes empty")
    func contentDisappears() async throws {
        let content = Content()
        let panel = NotchPanel(
            display: panel.state.display,
            pointerLocation: { .zero },
            collapsedContent: { Group { if content.isShown { Color.clear.frame(width: 36, height: 10) } } },
            expandedContent: { EmptyView() }, noticeContent: { EmptyView() }
        )
        defer { panel.close() }
        try await Task.sleep(for: .milliseconds(300))
        #expect(panel.state.collapsedWidth == 36)
        content.isShown = false
        try await Task.sleep(for: .milliseconds(300))
        #expect(panel.state.collapsedWidth == 0)
    }

    @Observable final class Content { var isShown = true }

    @Test("moves an open island as soon as its display changes")
    func displayChanges() {
        panel.expand()
        var display = panel.state.display
        display.frame = CGRect(x: 0, y: 0, width: 1800, height: 1169)
        display.notch = 807.5...992.5
        panel.move(to: display)
        #expect(panel.frame == NotchLayout.panelFrame(on: display, anchorX: 900))
        // The pointer is no longer over it.
        #expect(!panel.state.isExpanded)
    }

    @Test("keeps an open island in place when menu bar icons change")
    func iconsChange() async throws {
        let display = DisplayGeometry(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), barHeight: 24)
        let panel = NotchPanel(
            display: display,
            pointerLocation: { CGPoint(x: 960, y: 1080) },
            collapsedContent: { EmptyView() },
            expandedContent: { EmptyView() }, noticeContent: { EmptyView() }
        )
        defer { panel.close() }
        panel.expand()
        let frame = panel.frame
        panel.state.icons = [900...1000]
        try await Task.sleep(for: .milliseconds(300))
        #expect(panel.frame == frame)
        panel.collapse()
        try await Task.sleep(for: .milliseconds(300))
        #expect(panel.frame != frame)
    }

    @Test("keeps the list centered when the system always shows scroll bars")
    func permanentScrollBars() async throws {
        var list = CGRect.zero
        let panel = NotchPanel(
            display: panel.state.display,
            pointerLocation: { CGPoint(x: 756, y: 982) },
            collapsedContent: { EmptyView() },
            expandedContent: {
                Color.clear.frame(height: 2_000)
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { list = $0 }
            },
            noticeContent: { EmptyView() }
        )
        defer { panel.close() }
        panel.expand()
        try await Task.sleep(for: .milliseconds(500))
        let scrollView = try #require(panel.contentView.firstDescendant(of: NSScrollView.self))
        scrollView.scrollerStyle = .legacy
        try await Task.sleep(for: .milliseconds(300))
        #expect(list.width > 0)
        #expect(list.midX == panel.frame.width / 2)
    }

    private func panel(pointer: @escaping () -> CGPoint) -> NotchPanel<EmptyView, EmptyView, Color, EmptyView> {
        NotchPanel(
            display: panel.state.display, pointerLocation: pointer,
            collapsedContent: { EmptyView() }, expandedContent: { EmptyView() }, noticeContent: { Color.clear }
        )
    }

    @Test("a notice closes by itself")
    func noticeExpires() async throws {
        let panel = panel { .zero }
        defer { panel.close() }
        panel.showNotice(for: .milliseconds(200))
        try await Task.sleep(for: .milliseconds(50))
        #expect(panel.state.mode == .notice)
        try await Task.sleep(for: .milliseconds(500))
        #expect(panel.state.mode == .collapsed)
    }

    @Test("a notice stays while the pointer is inside, and closes once it leaves")
    func noticeUnderPointer() async throws {
        let panel = panel { CGPoint(x: 756, y: 970) }
        defer { panel.close() }
        panel.showNotice(for: .milliseconds(50))
        try await Task.sleep(for: .milliseconds(400))
        #expect(panel.state.mode == .notice)
        #expect(!panel.canShowNotice)
        panel.pointerExited()
        #expect(panel.state.mode == .collapsed)
    }

    @Test("a push turns a notice into the full island, which then stays open")
    func pushDuringNotice() async throws {
        let panel = panel { CGPoint(x: 756, y: 982) }
        defer { panel.close() }
        panel.showNotice(for: .milliseconds(100))
        panel.pointerMoved(to: CGPoint(x: 756, y: 982))
        #expect(panel.state.mode == .expanded)
        #expect(!panel.canShowNotice)
        panel.dismissNotice()
        try await Task.sleep(for: .milliseconds(400))
        #expect(panel.state.mode == .expanded)
    }

    @Test("only one display shows a notice, and none does while the user looks at an island")
    func severalDisplays() {
        var pointer = CGPoint(x: 100, y: 100)
        let first = panel { pointer }
        let second = NotchPanel(
            display: DisplayGeometry(frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), barHeight: 24),
            pointerLocation: { pointer },
            collapsedContent: { EmptyView() }, expandedContent: { EmptyView() }, noticeContent: { Color.clear }
        )
        defer { [first, second].forEach { $0.close() } }
        var shown = 0
        func show() {
            NotchPanelController.showNotice(for: .seconds(5), on: [first, second], pointer: pointer) { shown += 1 }
        }
        show()
        #expect(first.state.mode == .notice && second.state.mode == .collapsed)
        pointer = CGPoint(x: 2000, y: 100)
        show()
        #expect(first.state.mode == .collapsed && second.state.mode == .notice)
        #expect(shown == 2)

        first.expand()
        show()
        #expect(first.state.mode == .expanded && shown == 2)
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

private extension NSView {
    func firstDescendant<View: NSView>(of type: View.Type) -> View? {
        subviews.lazy.compactMap { $0 as? View ?? $0.firstDescendant(of: type) }.first
    }
}
