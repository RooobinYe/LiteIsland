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

/// Hosts the island and reports pointer movement over its visible part only.
private final class IslandTrackingView: NSView {
    var onPointerMoved: (() -> Void)?
    var onPointerExited: (() -> Void)?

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
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) { onPointerMoved?() }
    override func mouseMoved(with event: NSEvent) { onPointerMoved?() }
    override func mouseExited(with event: NSEvent) { onPointerExited?() }
}

/// The island on a single display.
@MainActor
final class NotchPanel<Collapsed: View, Expanded: View> {
    /// Long enough that slipping off the island and straight back does not close it.
    private static var collapseDelay: Duration { .milliseconds(150) }
    /// The pointer stops on the top pixel row, which can land at 0 or 1 depending on rounding.
    private static var edgeBand: CGFloat { 2 }

    let state: NotchState
    private let window = IslandWindow()
    private let trackingView = IslandTrackingView()
    private var isPointerAtEdge = false
    private var pendingCollapse: Task<Void, Never>?
    /// In global AppKit coordinates. Replaced in tests.
    private let pointerLocation: () -> CGPoint

    init(
        display: DisplayGeometry,
        pointerLocation: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        collapsedContent: @escaping (NotchWing) -> Collapsed,
        expandedContent: @escaping () -> Expanded
    ) {
        state = NotchState(display: display)
        self.pointerLocation = pointerLocation

        let hostingView = NSHostingView(rootView: NotchShellView(
            state: state,
            collapsedContent: collapsedContent,
            expandedContent: expandedContent,
            onLayoutChange: { [weak self] in self?.apply($0) }
        ))
        // The panel's size is fixed; the content must not try to change it.
        hostingView.sizingOptions = []
        hostingView.autoresizingMask = [.width, .height]
        trackingView.addSubview(hostingView)
        trackingView.onPointerMoved = { [weak self] in self?.pointerMoved(to: pointerLocation()) }
        trackingView.onPointerExited = { [weak self] in self?.pointerExited() }
        window.contentView = trackingView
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
        pendingCollapse?.cancel()
        window.close()
    }

    /// Draws the panel's current content, for visual snapshots.
    func renderContent() -> NSBitmapImageRep? {
        guard let view = window.contentView,
              let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return nil }
        view.cacheDisplay(in: view.bounds, to: image)
        return image
    }

    func expand() {
        guard !state.isExpanded else { return }
        withAnimation(.islandExpand) { state.isExpanded = true }
    }

    func collapse() {
        pendingCollapse?.cancel()
        pendingCollapse = nil
        guard state.isExpanded else { return }
        withAnimation(.islandCollapse) { state.isExpanded = false }
        if window.isKeyWindow {
            // Hands keyboard focus back to the app the user was typing in.
            window.orderOut(nil)
            window.orderFrontRegardless()
        }
    }

    // MARK: - Pointer

    /// Expands when the pointer arrives at the top screen edge. Merely crossing the island on
    /// the way to the menu bar does nothing.
    /// - Parameter location: In global AppKit coordinates.
    func pointerMoved(to location: CGPoint) {
        pendingCollapse?.cancel()
        pendingCollapse = nil
        let wasAtEdge = isPointerAtEdge
        isPointerAtEdge = state.display.frame.maxY - location.y < Self.edgeBand
        if isPointerAtEdge, !wasAtEdge { expand() }
    }

    func pointerExited() {
        isPointerAtEdge = false
        guard state.isExpanded, pendingCollapse == nil else { return }
        pendingCollapse = Task { [weak self] in
            try? await Task.sleep(for: Self.collapseDelay)
            guard !Task.isCancelled else { return }
            self?.collapse()
        }
    }

    // MARK: - Layout

    private func apply(_ layout: NotchLayout) {
        // Moving an open island would pull it away from under the pointer.
        if !state.isExpanded {
            let frame = NotchLayout.panelFrame(on: state.display, anchorX: layout.anchorX)
            if window.frame != frame { window.setFrame(frame, display: true) }
        }
        let bounds = trackingView.bounds
        trackingView.islandRect = CGRect(
            x: bounds.midX + layout.offsetX - layout.size.width / 2,
            y: 0,
            width: layout.size.width,
            height: layout.size.height
        )
        // The island may have shrunk away from a resting pointer, which sends no exit event.
        if state.isExpanded, !islandContainsPointer { pointerExited() }
    }

    private var islandContainsPointer: Bool {
        let pointer = trackingView.convert(window.convertPoint(fromScreen: pointerLocation()), from: nil)
        // The topmost pixel row can be reported as lying just outside of the panel.
        return trackingView.islandRect.insetBy(dx: 0, dy: -2).contains(pointer)
    }
}
