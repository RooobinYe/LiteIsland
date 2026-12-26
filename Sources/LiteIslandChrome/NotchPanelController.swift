import AppKit
import SwiftUI

/// Shows an island at the top of every display: around the physical notch where there is one,
/// top center elsewhere.
///
/// Knows nothing about what it displays. `collapsedContent` sits to the left of the notch (only
/// the bare notch remains while it is empty) and `expandedContent` fills the expanded island,
/// which scrolls when the content is too tall. `noticeContent` takes its place while the island
/// opens by itself. `backdrop` fills the open island behind either of them, including the bar beside
/// the notch, whose height it receives. It stays in place while the content scrolls.
@MainActor
public final class NotchPanelController<Collapsed: View, Expanded: View, Notice: View, Backdrop: View> {
    private let collapsedContent: () -> Collapsed
    private let expandedContent: () -> Expanded
    private let noticeContent: () -> Notice
    private let backdrop: (CGFloat) -> Backdrop
    private var panels: [CGDirectDisplayID: NotchPanel<Collapsed, Expanded, Notice, Backdrop>] = [:]
    private var observers: [Task<Void, Never>] = []
    private var iconLookup: Task<Void, Never>?

    public init(
        @ViewBuilder collapsedContent: @escaping () -> Collapsed,
        @ViewBuilder expandedContent: @escaping () -> Expanded,
        @ViewBuilder noticeContent: @escaping () -> Notice,
        @ViewBuilder backdrop: @escaping (CGFloat) -> Backdrop
    ) {
        self.collapsedContent = collapsedContent
        self.expandedContent = expandedContent
        self.noticeContent = noticeContent
        self.backdrop = backdrop
    }

    /// Whether the islands are on screen at all. While false they cannot be opened either.
    public var isPresented = false {
        didSet {
            guard isPresented != oldValue else { return }
            if isPresented {
                if observers.isEmpty { observeSystem() }
                updateDisplays()
            } else {
                panels.values.forEach { $0.hide() }
            }
        }
    }

    public func collapse() {
        panels.values.forEach { $0.collapse() }
    }

    /// Opens the island for a moment on the display that the user is working on.
    ///
    /// - Parameter prepare: Called right before, unless the user is already looking at an island.
    public func showNotice(for duration: Duration, prepare: () -> Void) {
        guard isPresented else { return }
        Self.showNotice(for: duration, on: Array(panels.values), pointer: NSEvent.mouseLocation, prepare: prepare)
    }

    static func showNotice(
        for duration: Duration,
        on panels: [NotchPanel<Collapsed, Expanded, Notice, Backdrop>],
        pointer: CGPoint,
        prepare: () -> Void
    ) {
        guard panels.allSatisfy(\.canShowNotice),
              let panel = panels.first(where: { $0.state.display.frame.contains(pointer) }) ?? panels.first
        else { return }
        // All displays share the content, so an earlier notice elsewhere would show the new one too.
        for other in panels where other !== panel { other.dismissNotice() }
        prepare()
        panel.showNotice(for: duration)
    }

    /// Closes the island if it opened by itself.
    public func dismissNotice() {
        panels.values.forEach { $0.dismissNotice() }
    }

    private func observeSystem() {
        observe(NSApplication.didChangeScreenParametersNotification, in: .default) { controller in
            controller.updateDisplays()
            // `NSScreen.screens` can still be out of date when the notification arrives.
            try? await Task.sleep(for: .milliseconds(500))
            controller.updateDisplays()
        }
        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ] {
            observe(name, in: NSWorkspace.shared.notificationCenter) { $0.updateIcons() }
        }
    }

    private func observe(
        _ name: Notification.Name,
        in center: NotificationCenter,
        handler: @escaping @MainActor (NotchPanelController) async -> Void
    ) {
        observers.append(Task { [weak self] in
            for await _ in center.notifications(named: name).map({ _ in () }) {
                guard let self else { return }
                await handler(self)
            }
        })
    }

    private func updateDisplays() {
        guard isPresented else { return }
        var remaining = panels
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            else { continue }
            let display = DisplayGeometry(screen: screen)
            let panel = remaining.removeValue(forKey: id) ?? NotchPanel(
                display: display,
                collapsedContent: collapsedContent,
                expandedContent: expandedContent,
                noticeContent: noticeContent,
                backdrop: backdrop
            )
            panel.move(to: display)
            panel.show()
            panels[id] = panel
        }
        for (id, panel) in remaining {
            panel.close()
            panels[id] = nil
        }
        updateIcons()
    }

    /// Runs only when something happened that can move menu bar icons. Beside a notch the island
    /// never reaches them.
    private func updateIcons() {
        iconLookup?.cancel()
        guard isPresented, panels.values.contains(where: { $0.state.display.notch == nil }) else { return }
        iconLookup = Task { [weak self] in
            // An app that has just launched needs a moment to add its icon.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            // Background-only processes cannot own an icon, and many never answer.
            let processes = NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy != .prohibited }
                .map(\.processIdentifier)
            let frames = await MenuBarIcons.frames(ownedBy: processes)
            guard !Task.isCancelled, let self else { return }
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            for panel in panels.values {
                panel.state.icons = MenuBarIcons.ranges(
                    of: frames, on: panel.state.display, primaryDisplayHeight: primaryHeight
                )
            }
        }
    }
}
