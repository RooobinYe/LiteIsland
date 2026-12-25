import LiteIslandCore

/// Brings the window, tab, or conversation behind a session to the front.
///
/// Every jump first selects the exact spot, then activates the app. If the exact spot is gone or
/// a permission is missing, the click still leads to the right app.
public struct FocusRouter: Sendable {
    private let system: FocusSystem
    private let tmuxExecutable: String?

    public init() {
        self.init(system: .live, tmuxExecutable: Tmux.installedExecutable)
    }

    init(system: FocusSystem, tmuxExecutable: String?) {
        self.system = system
        self.tmuxExecutable = tmuxExecutable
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
        case let .terminal(route):
            return await focus(route)
        }
    }

    private func focus(_ route: TerminalRoute) async -> Bool {
        var tty = route.tty
        var app = route.bundleIdentifier
            ?? route.program.flatMap(TerminalApp.init(program:))?.bundleIdentifier

        if let pane = route.tmuxPane {
            // The pane's own TTY exists only inside tmux, and the captured app is wherever the
            // server was first started. Both have to come from the client showing the session now.
            let client = await showTmuxPane(pane, socket: route.tmuxSocket)
            tty = client?.tty
            app = client.flatMap { system.appOwningProcess($0.pid) } ?? app
        }

        // Launching a terminal that has quit would only present an unrelated new window.
        guard let app, system.isRunning(app) else { return false }
        if let tty, let terminal = TerminalApp(rawValue: app) {
            _ = await system.run(terminal.selectTab(tty: tty))
        }
        return await system.activate(app)
    }

    private func showTmuxPane(_ pane: String, socket: String?) async -> Tmux.Client? {
        guard let tmuxExecutable else { return nil }
        let tmux = Tmux(executable: tmuxExecutable, socket: socket)
        guard let output = await system.run(tmux.selectPane(pane)), let client = Tmux.client(from: output)
        else { return nil }
        _ = await system.run(tmux.show(pane, in: client))
        return client
    }
}
