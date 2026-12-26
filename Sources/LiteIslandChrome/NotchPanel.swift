import AppKit
import SwiftUI

/// Borderless panel that floats over the menu bar in every Space, including fullscreen ones.
private final class IslandWindow: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        level = NSWindow.Level(NSWindow.Level.mainMenu.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
        animationBehavior = .none
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }

    /// A window that is not key spends the first click on becoming key, unless the clicked view
    /// accepts first mouse, and SwiftUI's own views inside a scroll view do not. Taking key
    /// focus before AppKit routes the click makes a single click enough everywhere.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow { makeKey() }
        super.sendEvent(event)
    }

    /// AppKit would otherwise push the panel below the menu bar when displays change.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Receives the island's tracking events.
///
/// Must not be the view itself: SwiftUI tracks the pointer across the entire panel for its own
/// hover effects, and those events reach every superview through the responder chain. They would
/// open the island from anywhere along the panel's width.
private final class PointerObserver: NSResponder {
    var onMoved: (() -> Void)?
    var onExited: (() -> Void)?

    override func mouseEntered(with event: NSEvent) { onMoved?() }
    override func mouseMoved(with event: NSEvent) { onMoved?() }
    override func mouseExited(with event: NSEvent) { onExited?() }
}

/// Hosts the island and tracks the pointer over its visible part only.
private final class IslandTrackingView: NSView {
    let pointer = PointerObserver()

    /// The island itself, without the panel's transparent surroundings.
    var islandRect: CGRect = .zero {
        didSet { if islandRect != oldValue { updateTrackingAreas() } }
    }

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: islandRect,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways],
            owner: pointer
        ))
    }
}

/// The island on a single display.
@MainActor
final class NotchPanel<Collapsed: View, Expanded: View, Notice: View, Backdrop: View> {
    /// The pointer stops on the top pixel row, which can land at 0 or 1 depending on rounding.
    private static var edgeBand: CGFloat { 2 }

    let state: NotchState
    private let window = IslandWindow()
    private let trackingView = IslandTrackingView()
    private var isPointerOnTrigger = false
    private var noticeTimer: Task<Void, Never>?
    /// In global AppKit coordinates. Replaced in tests.
    private let pointerLocation: () -> CGPoint

    init(
        display: DisplayGeometry,
        pointerLocation: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        collapsedContent: @escaping () -> Collapsed,
        expandedContent: @escaping () -> Expanded,
        noticeContent: @escaping () -> Notice,
        backdrop: @escaping (CGFloat) -> Backdrop = { _ in EmptyView() }
    ) {
        state = NotchState(display: display)
        self.pointerLocation = pointerLocation

        let hostingView = NSHostingView(rootView: NotchShellView(
            state: state,
            collapsedContent: collapsedContent,
            expandedContent: expandedContent,
            noticeContent: noticeContent,
            backdrop: backdrop,
            onLayoutChange: { [weak self] in self?.apply($0) }
        ))
        // The panel's size is fixed; the content must not try to change it.
        hostingView.sizingOptions = []
        hostingView.autoresizingMask = [.width, .height]
        trackingView.addSubview(hostingView)
        trackingView.pointer.onMoved = { [weak self] in self?.pointerMoved(to: pointerLocation()) }
        trackingView.pointer.onExited = { [weak self] in self?.pointerExited() }
        window.contentView = trackingView
        apply(state.layout)
    }

    /// The panel's position, in global AppKit coordinates.
    var frame: CGRect { window.frame }

    /// Follows a change of the display's size, position, or notch, even while the island is open:
    /// its old position means nothing on the new geometry.
    func move(to display: DisplayGeometry) {
        guard display != state.display else { return }
        state.display = display
        place(state.layout)
        apply(state.layout)
    }

    func show() {
        apply(state.layout)
        window.orderFrontRegardless()
    }

    func hide() {
        collapse()
        window.orderOut(nil)
    }

    func close() {
        window.close()
    }

    /// The view containing the island and its transparent surroundings.
    var contentView: NSView { trackingView }

    /// Draws the panel's current content, for visual snapshots.
    func renderContent() -> NSBitmapImageRep? {
        let view = contentView
        guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: image)
        return image
    }

    func expand() {
        guard state.mode != .expanded else { return }
        noticeTimer?.cancel()
        withAnimation(.islandExpand) { state.mode = .expanded }
    }

    /// False while the user is looking at the island, whose content must not change under the pointer.
    var canShowNotice: Bool {
        switch state.mode {
        case .collapsed: true
        case .expanded: false
        case .notice: !islandContainsPointer
        }
    }

    /// Opens the island by itself. It closes again after the duration, or once a pointer that is
    /// inside by then leaves.
    func showNotice(for duration: Duration) {
        guard canShowNotice else { return }
        withAnimation(.islandExpand) { state.mode = .notice }
        noticeTimer?.cancel()
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self, !islandContainsPointer else { return }
            dismissNotice()
        }
    }

    func dismissNotice() {
        if state.mode == .notice { collapse() }
    }

    func collapse() {
        guard state.isExpanded else { return }
        noticeTimer?.cancel()
        withAnimation(.islandCollapse) { state.mode = .collapsed }
        if window.isKeyWindow {
            // Hands keyboard focus back to the app the user was typing in.
            window.orderOut(nil)
            window.orderFrontRegardless()
        }
    }

    // MARK: - Pointer

    /// Expands when the pointer arrives at the top screen edge, exactly within the width that the
    /// collapsed island currently occupies. Merely crossing the island on
    /// the way to the menu bar does nothing.
    /// - Parameter location: In global AppKit coordinates.
    func pointerMoved(to location: CGPoint) {
        let wasOnTrigger = isPointerOnTrigger
        isPointerOnTrigger = state.display.frame.maxY - location.y < Self.edgeBand
            && state.collapsedLayout.horizontalRange.contains(location.x)
        if isPointerOnTrigger, !wasOnTrigger { expand() }
    }

    func pointerExited() {
        isPointerOnTrigger = false
        collapse()
    }

    // MARK: - Layout

    private func apply(_ layout: NotchLayout) {
        // Making way for a menu bar icon would pull an open island away from under the pointer.
        if !state.isExpanded { place(layout) }
        let bounds = trackingView.bounds
        trackingView.islandRect = CGRect(
            x: bounds.midX + layout.offsetX - layout.size.width / 2,
            y: 0,
            width: layout.size.width,
            height: layout.size.height
        )
        // The island may have shrunk away from a resting pointer, which sends no exit event.
        // A notice opens without any pointer.
        if state.mode == .expanded, !islandContainsPointer { pointerExited() }
    }

    private func place(_ layout: NotchLayout) {
        let frame = NotchLayout.panelFrame(on: state.display, anchorX: layout.anchorX)
        if window.frame != frame { window.setFrame(frame, display: true) }
    }

    private var islandContainsPointer: Bool {
        let pointer = trackingView.convert(window.convertPoint(fromScreen: pointerLocation()), from: nil)
        // The topmost pixel row can be reported as lying just outside of the panel.
        return trackingView.islandRect.insetBy(dx: 0, dy: -2).contains(pointer)
    }
}
