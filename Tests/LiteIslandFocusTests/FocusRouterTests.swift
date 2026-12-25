import LiteIslandCore
import os
import Testing
@testable import LiteIslandFocus

/// Records what the router does to a pretend system.
private final class SystemRecorder: Sendable {
    enum Step: Equatable {
        case run(Command)
        case raiseWindow(app: String, title: String)
        case activate(String)
        case open(String, app: String)
    }

    private let recorded = OSAllocatedUnfairLock(initialState: [Step]())
    var steps: [Step] { recorded.withLock { $0 } }

    func system(
        running: Set<String> = [],
        output: @escaping @Sendable (Command) -> String? = { _ in "" }
    ) -> FocusSystem {
        let record: @Sendable (Step) -> Void = { step in self.recorded.withLock { $0.append(step) } }
        return FocusSystem(
            run: { record(.run($0)); return output($0) },
            isRunning: { running.contains($0) },
            raiseWindow: { record(.raiseWindow(app: $0, title: $1)) },
            activate: { record(.activate($0)); return true },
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
            system: recorder.system(running: [ghostty], output: { _ in nil })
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

    @Test("does not launch a terminal that has quit")
    func quitTerminal() async {
        let router = FocusRouter(system: recorder.system())
        #expect(await !router.focus(.terminal(bundleIdentifier: ghostty, tty: "/dev/ttys003")))
        #expect(recorder.steps.isEmpty)
    }

    @Test("raises the hinted window of a desktop app first")
    func windowHint() async {
        let router = FocusRouter(system: recorder.system())
        await router.focus(.desktopApp(bundleIdentifier: "app", windowHint: "LiteIsland"))
        #expect(recorder.steps == [.raiseWindow(app: "app", title: "LiteIsland"), .activate("app")])
    }

    @Test("opens an exact conversation in the app it belongs to")
    func deepLink() async throws {
        let router = FocusRouter(system: recorder.system())
        let link = try #require(DeepLink(prefix: "codex://threads/", id: "019b-4f"))
        await router.focus(.desktopApp(bundleIdentifier: "app", windowHint: "LiteIsland", deepLink: link))
        #expect(recorder.steps == [.activate("app"), .open("codex://threads/019b-4f", app: "app")])
    }
}
