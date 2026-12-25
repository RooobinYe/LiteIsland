import LiteIslandCore

/// Brings the window, tab, or conversation behind a session to the front.
///
/// Every jump first selects the exact spot, then activates the app. If the exact spot is gone or
/// a permission is missing, the click still leads to the right app.
public struct FocusRouter: Sendable {
    private let system: FocusSystem

    public init() {
        self.init(system: .live)
    }

    init(system: FocusSystem) {
        self.system = system
    }

    /// - Returns: Whether an app was activated.
    @discardableResult
    public func focus(_ target: FocusTarget) async -> Bool {
        switch target {
        case let .desktopApp(bundleIdentifier, windowHint, deepLink):
            if deepLink == nil, let windowHint {
                await system.raiseWindow(bundleIdentifier, windowHint)
            }
            guard await system.activate(bundleIdentifier) else { return false }
            if let deepLink { await system.open(deepLink, bundleIdentifier) }
            return true
        case let .terminal(bundleIdentifier, tty):
            // Launching a terminal that has quit would only present an unrelated new window.
            guard system.isRunning(bundleIdentifier) else { return false }
            if let selectTab = TerminalTab.select(tty: tty, in: bundleIdentifier) {
                _ = await system.run(selectTab)
            }
            return await system.activate(bundleIdentifier)
        }
    }
}
