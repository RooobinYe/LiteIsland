import AppKit
import LiteIslandCore

/// The router's access to other apps, replaced in tests. Apps are named by bundle identifier.
struct FocusSystem: Sendable {
    var run: @Sendable (Command) async -> Bool
    /// Raises the window whose title contains the given text, if there is one.
    var raiseWindow: @Sendable (_ app: String, _ title: String) async -> Void
    /// Brings the app to the front, launching it if needed. Returns whether that worked.
    var launch: @Sendable (_ app: String) async -> Bool
    /// Brings the app to the front if it is running. Returns whether it is.
    var activate: @Sendable (_ app: String) async -> Bool
    var open: @Sendable (DeepLink, _ app: String) async -> Void
}

extension FocusSystem {
    static let live = FocusSystem(
        run: { await $0.run() },
        raiseWindow: { app, title in
            guard let process = runningApp(app)?.processIdentifier else { return }
            await AppWindows.raise(titleContaining: title, of: process)
        },
        launch: { app in
            guard let url = location(of: app) else { return false }
            await handOverActivation(to: app)
            // Acts like a click in the Dock, which also reopens a closed main window.
            return await (try? NSWorkspace.shared.openApplication(at: url, configuration: .init())) != nil
        },
        activate: { app in
            await handOverActivation(to: app)
            // Tied to the running process, so it cannot launch an app that quits in the meantime.
            guard let running = runningApp(app) else { return false }
            running.unhide()
            return running.activate()
        },
        open: { link, app in
            // Naming the app keeps the link from being handled by any other one.
            guard let location = location(of: app) else { return }
            _ = try? await NSWorkspace.shared.open(
                [link.url], withApplicationAt: location, configuration: .init()
            )
        }
    )

    /// The click made LiteIsland the app the user is dealing with. Unless it hands that over, macOS
    /// returns to the previous app a moment after the jump.
    @MainActor
    private static func handOverActivation(to app: String) {
        NSApplication.shared.yieldActivation(toApplicationWithBundleIdentifier: app)
    }

    private static func runningApp(_ app: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: app).first { !$0.isTerminated }
    }

    /// Prefers the running copy in case several are installed.
    private static func location(of app: String) -> URL? {
        runningApp(app)?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)
    }
}
