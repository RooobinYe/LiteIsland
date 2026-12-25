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
        owners: [Int32: String] = [:],
        output: @escaping @Sendable (Command) -> String? = { _ in "" }
    ) -> FocusSystem {
        let record: @Sendable (Step) -> Void = { step in self.recorded.withLock { $0.append(step) } }
        return FocusSystem(
            run: { record(.run($0)); return output($0) },
            isRunning: { running.contains($0) },
            appOwningProcess: { owners[$0] },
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
    private let iTerm = "com.googlecode.iterm2"

    @Test("selects the tab before activating the terminal")
    func terminalTab() async {
        let router = FocusRouter(system: recorder.system(running: [ghostty]), tmuxExecutable: nil)
        let route = TerminalRoute(program: "ghostty", bundleIdentifier: ghostty, tty: "/dev/ttys003")
        #expect(await router.focus(.terminal(route)))
        #expect(recorder.steps == [.run(TerminalApp.ghostty.selectTab(tty: "/dev/ttys003")), .activate(ghostty)])
    }

    @Test("still activates the terminal when the tab cannot be selected")
    func closedTab() async {
        let router = FocusRouter(
            system: recorder.system(running: [ghostty], output: { _ in nil }), tmuxExecutable: nil
        )
        #expect(await router.focus(.terminal(TerminalRoute(bundleIdentifier: ghostty, tty: "/dev/ttys003"))))
        #expect(recorder.steps.last == .activate(ghostty))
    }

    @Test("recognizes a terminal by TERM_PROGRAM alone")
    func terminalProgram() async {
        let router = FocusRouter(system: recorder.system(running: [iTerm]), tmuxExecutable: nil)
        await router.focus(.terminal(TerminalRoute(program: "iTerm.app", tty: "/dev/ttys003")))
        #expect(recorder.steps == [.run(TerminalApp.iTerm.selectTab(tty: "/dev/ttys003")), .activate(iTerm)])
    }

    @Test("only activates a terminal it cannot script")
    func otherTerminal() async {
        let router = FocusRouter(system: recorder.system(running: ["dev.warp.Warp"]), tmuxExecutable: nil)
        await router.focus(.terminal(TerminalRoute(bundleIdentifier: "dev.warp.Warp", tty: "/dev/ttys003")))
        #expect(recorder.steps == [.activate("dev.warp.Warp")])
    }

    @Test("does not launch a terminal that has quit")
    func quitTerminal() async {
        let router = FocusRouter(system: recorder.system(), tmuxExecutable: nil)
        #expect(await !router.focus(.terminal(TerminalRoute(bundleIdentifier: ghostty, tty: "/dev/ttys003"))))
        #expect(recorder.steps.isEmpty)
    }

    @Test("follows a tmux pane to the terminal that shows it now")
    func tmuxPane() async {
        let tmux = Tmux(executable: "/bin/tmux", socket: "/tmp/tmux-501/work")
        let router = FocusRouter(
            system: recorder.system(running: [ghostty, iTerm], owners: [42: iTerm]) {
                $0 == tmux.selectPane("%5") ? "$1\n$1 100 42 /dev/ttys007\n" : ""
            },
            tmuxExecutable: "/bin/tmux"
        )
        // The server was started from Ghostty, but its session is now attached in iTerm.
        await router.focus(.terminal(TerminalRoute(
            program: "tmux", bundleIdentifier: ghostty, tty: "/dev/ttys001",
            tmuxPane: "%5", tmuxSocket: "/tmp/tmux-501/work"
        )))
        #expect(recorder.steps == [
            .run(tmux.selectPane("%5")),
            .run(tmux.show("%5", in: .init(tty: "/dev/ttys007", pid: 42))),
            .run(TerminalApp.iTerm.selectTab(tty: "/dev/ttys007")),
            .activate(iTerm),
        ])
    }

    @Test("activates the captured terminal when the tmux session is detached")
    func detachedTmux() async {
        let router = FocusRouter(
            system: recorder.system(running: [ghostty], output: { _ in "$1\n" }), tmuxExecutable: "/bin/tmux"
        )
        await router.focus(.terminal(TerminalRoute(bundleIdentifier: ghostty, tty: "/dev/ttys001", tmuxPane: "%5")))
        #expect(recorder.steps == [
            .run(Tmux(executable: "/bin/tmux").selectPane("%5")),
            .activate(ghostty),
        ])
    }

    @Test("raises the hinted window of a desktop app first")
    func windowHint() async {
        let router = FocusRouter(system: recorder.system(), tmuxExecutable: nil)
        await router.focus(.desktopApp(bundleIdentifier: "app", windowHint: "LiteIsland"))
        #expect(recorder.steps == [.raiseWindow(app: "app", title: "LiteIsland"), .activate("app")])
    }

    @Test("opens an exact conversation in the app it belongs to")
    func deepLink() async throws {
        let router = FocusRouter(system: recorder.system(), tmuxExecutable: nil)
        let link = try #require(DeepLink(prefix: "codex://threads/", id: "019b-4f"))
        await router.focus(.desktopApp(bundleIdentifier: "app", windowHint: "LiteIsland", deepLink: link))
        #expect(recorder.steps == [.activate("app"), .open("codex://threads/019b-4f", app: "app")])
    }
}

@Suite("tmux")
struct TmuxTests {
    @Test("prefers the client showing the session, then the most recently used one")
    func client() {
        let others = "$2 900 11 /dev/ttys001\n$3 950 12 /dev/ttys002\n"
        #expect(Tmux.client(from: "$1\n" + others) == .init(tty: "/dev/ttys002", pid: 12))
        #expect(Tmux.client(from: "$1\n" + others + "$1 100 13 /dev/ttys003\n$1 200 14 /dev/ttys004\n")
            == .init(tty: "/dev/ttys004", pid: 14))
    }

    @Test("has no client without a session, clients, or readable output", arguments: ["", "$1\n", "$1\nnonsense\n"])
    func noClient(output: String) {
        #expect(Tmux.client(from: output) == nil)
    }

    @Test("names the server only when it is not the default one")
    func socket() {
        let client = Tmux.Client(tty: "/dev/ttys001", pid: 1)
        #expect(Tmux(executable: "t").show("%1", in: client).arguments
            == ["switch-client", "-c", "/dev/ttys001", "-t", "%1"])
        #expect(Tmux(executable: "t", socket: "/a b/s").show("%1", in: client).arguments
            == ["-S", "/a b/s", "switch-client", "-c", "/dev/ttys001", "-t", "%1"])
    }
}
