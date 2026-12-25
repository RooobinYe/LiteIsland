import AppKit
import LiteIslandCore

/// The router's access to other apps, replaced in tests. Apps are named by bundle identifier.
struct FocusSystem: Sendable {
    var run: @Sendable (Command) async -> String?
    var isRunning: @Sendable (_ app: String) -> Bool
    var appOwningProcess: @Sendable (Int32) -> String?
    /// Raises the window whose title contains the given text, if there is one.
    var raiseWindow: @Sendable (_ app: String, _ title: String) async -> Void
    /// Brings the app to the front, launching it if needed. Returns whether that worked.
    var activate: @Sendable (_ app: String) async -> Bool
    var open: @Sendable (DeepLink, _ app: String) async -> Void
}

extension FocusSystem {
    static let live = FocusSystem(
        run: { await $0.run() },
        isRunning: { runningApp($0) != nil },
        appOwningProcess: { pid in
            ProcessEntry.ancestors(of: pid).last.flatMap { ProcessEntry.bundleIdentifier(of: $0.pid) }
        },
        raiseWindow: { app, title in
            guard let process = runningApp(app)?.processIdentifier else { return }
            await AppWindows.raise(titleContaining: title, of: process)
        },
        activate: { app in
            guard let url = location(of: app) else { return false }
            // The click made LiteIsland the app the user is dealing with. Unless it hands that
            // over, macOS returns to the previous app a moment after the jump.
            await NSApplication.shared.yieldActivation(toApplicationWithBundleIdentifier: app)
            // Acts like a click in the Dock: it unhides the app, switches Spaces, and reopens a
            // closed main window, none of which `NSRunningApplication.activate()` does reliably.
            return await (try? NSWorkspace.shared.openApplication(at: url, configuration: .init())) != nil
        },
        open: { link, app in
            // Naming the app keeps the link from being handled by any other one.
            guard let location = location(of: app) else { return }
            _ = try? await NSWorkspace.shared.open(
                [link.url], withApplicationAt: location, configuration: .init()
            )
        }
    )

    private static func runningApp(_ app: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: app).first
    }

    /// Prefers the running copy in case several are installed.
    private static func location(of app: String) -> URL? {
        runningApp(app)?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)
    }
}
