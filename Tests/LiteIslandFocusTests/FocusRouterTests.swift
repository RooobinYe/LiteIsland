import AppKit
import LiteIslandCore
import os
import Testing
@testable import LiteIslandFocus

/// Records what the router does to a pretend system.
private final class SystemRecorder: Sendable {
    enum Step: Equatable {
        case run(Command)
        case raiseWindow(app: String, title: String)
        case launch(String)
        case activate(String)
        case open(String, app: String)
    }

    private let recorded = OSAllocatedUnfairLock(initialState: [Step]())
    var steps: [Step] { recorded.withLock { $0 } }

    func system(
        running: Set<String> = [],
        scriptSucceeds: Bool = true
    ) -> FocusSystem {
        let record: @Sendable (Step) -> Void = { step in self.recorded.withLock { $0.append(step) } }
        return FocusSystem(
            run: { record(.run($0)); return scriptSucceeds },
            raiseWindow: { record(.raiseWindow(app: $0, title: $1)) },
            launch: { record(.launch($0)); return true },
            activate: { record(.activate($0)); return running.contains($0) },
            open: { record(.open($0.url.absoluteString, app: $1)) }
        )
    }
}

@Suite("FocusRouter")
struct FocusRouterTests {
    private let recorder = SystemRecorder()
    private let ghostty = "com.mitchellh.ghostty"

    @Test("selects the tab before activating the terminal")
    func terminalTab() async throws {
        let router = FocusRouter(system: recorder.system(running: [ghostty]))
        let selectTab = try #require(TerminalTab.select(tty: "/dev/ttys003", in: ghostty))
        #expect(await router.focus(.terminal(bundleIdentifier: ghostty, tty: "/dev/ttys003")))
        #expect(recorder.steps == [.run(selectTab), .activate(ghostty)])
    }

    @Test("still activates the terminal when the tab cannot be selected")
    func closedTab() async {
        let router = FocusRouter(
            system: recorder.system(running: [ghostty], scriptSucceeds: false)
        )
        #expect(await router.focus(.terminal(bundleIdentifier: ghostty, tty: "/dev/ttys003")))
        #expect(recorder.steps.last == .activate(ghostty))
    }

    @Test("only activates a terminal it cannot script")
    func otherTerminal() async {
        let router = FocusRouter(system: recorder.system(running: ["other.terminal"]))
        await router.focus(.terminal(bundleIdentifier: "other.terminal", tty: "/dev/ttys003"))
        #expect(recorder.steps == [.activate("other.terminal")])
    }

    @Test("does not launch a terminal that has quit, even while its script was running")
    func quitTerminal() async {
        let router = FocusRouter(system: recorder.system())
        #expect(await !router.focus(.terminal(bundleIdentifier: ghostty, tty: "/dev/ttys003")))
        #expect(recorder.steps.last == .activate(ghostty))
    }

    /// Uses an app that ships with macOS and that nobody keeps open while running tests.
    @Test("really leaves an app alone that is not running", .enabled(if: !isChessRunning))
    func notRunning() async {
        #expect(await !FocusSystem.live.activate("com.apple.Chess"))
        #expect(!Self.isChessRunning)
    }

    private static var isChessRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Chess").isEmpty
    }

    @Test("raises the hinted window of a desktop app first")
    func windowHint() async {
        let router = FocusRouter(system: recorder.system())
        await router.focus(.desktopApp(bundleIdentifier: "app", windowHint: "LiteIsland"))
        #expect(recorder.steps == [.raiseWindow(app: "app", title: "LiteIsland"), .launch("app")])
    }

    @Test("opens an exact conversation in the app it belongs to")
    func deepLink() async throws {
        let router = FocusRouter(system: recorder.system())
        let link = try #require(DeepLink(prefix: "codex://threads/", id: "019b-4f"))
        await router.focus(.desktopApp(bundleIdentifier: "app", windowHint: "LiteIsland", deepLink: link))
        #expect(recorder.steps == [.launch("app"), .open("codex://threads/019b-4f", app: "app")])
    }
}
