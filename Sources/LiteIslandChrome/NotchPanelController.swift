import AppKit
import SwiftUI

/// Shows the island around the physical notch. Displays without one never get an island, so there
/// is none while the lid of the MacBook is closed.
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
    /// Nil without a display that has a notch.
    private var panel: NotchPanel<Collapsed, Expanded, Notice, Backdrop>?
    private var observers: [Task<Void, Never>] = []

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

    /// Whether the island is on screen at all. While false it cannot be opened either.
    public var isPresented = false {
        didSet {
            guard isPresented != oldValue else { return }
            if isPresented {
                if observers.isEmpty { observeSystem() }
                updateDisplay()
            } else {
                panel?.hide()
            }
        }
    }

    public func collapse() {
        panel?.collapse()
    }

    /// Opens the island for a moment.
    ///
    /// - Parameter prepare: Called right before, unless the user is already looking at the island.
    public func showNotice(for duration: Duration, prepare: () -> Void) {
        guard isPresented, let panel, panel.canShowNotice else { return }
        prepare()
        panel.showNotice(for: duration)
    }

    /// Closes the island if it opened by itself.
    public func dismissNotice() {
        panel?.dismissNotice()
    }

    private func observeSystem() {
        observe(NSApplication.didChangeScreenParametersNotification, in: .default) { controller in
            controller.updateDisplay()
            // `NSScreen.screens` can still be out of date when the notification arrives.
            try? await Task.sleep(for: .milliseconds(500))
            controller.updateDisplay()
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

    private func updateDisplay() {
        guard isPresented else { return }
        guard let display = NSScreen.screens.lazy.compactMap(DisplayGeometry.init(screen:)).first else {
            panel?.close()
            panel = nil
            return
        }
        let panel = panel ?? NotchPanel(
            display: display,
            collapsedContent: collapsedContent,
            expandedContent: expandedContent,
            noticeContent: noticeContent,
            backdrop: backdrop
        )
        self.panel = panel
        panel.move(to: display)
        panel.show()
    }
}
