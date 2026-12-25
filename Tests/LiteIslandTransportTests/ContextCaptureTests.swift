import LiteIslandCore
import Testing
@testable import LiteIslandBridge

/// Process trees and environments as observed on a real machine for each kind of host.
@Suite("Hook context capture")
struct ContextCaptureTests {
    private func entry(_ pid: Int32, parent: Int32, _ name: String, tty: String? = nil) -> ProcessEntry {
        ProcessEntry(pid: pid, parentPID: parent, name: name, tty: tty)
    }

    private func resolve(
        _ ancestors: [ProcessEntry],
        environment: [String: String] = [:],
        forwarding variables: [String] = [],
        apps: [Int32: String] = [:]
    ) -> HookContext {
        ContextCapture.resolve(
            process: entry(100, parent: ancestors.first?.pid ?? 1, "liteisland-brid"),
            ancestors: ancestors,
            environment: environment,
            cwd: "/repo",
            forwarding: variables,
            bundleIdentifier: { apps[$0] }
        )
    }

    @Test("CLI in a terminal tab, with the hook detached from the terminal")
    func terminalTab() {
        let context = resolve(
            [
                entry(90, parent: 80, "sh"),
                entry(80, parent: 70, "claude", tty: "/dev/ttys003"),
                entry(70, parent: 60, "zsh", tty: "/dev/ttys003"),
                entry(60, parent: 50, "login", tty: "/dev/ttys003"),
                entry(50, parent: 1, "ghostty"),
            ],
            environment: ["TERM_PROGRAM": "ghostty", "GHOSTTY_SURFACE_ID": "S1"],
            apps: [50: "com.mitchellh.ghostty"]
        )
        #expect(context == HookContext(
            hostPID: 80, cwd: "/repo", bundleIdentifier: "com.mitchellh.ghostty",
            tty: "/dev/ttys003", terminalProgram: "ghostty", ghosttySurfaceID: "S1"
        ))
        #expect(context.defaultFocusTarget == .terminal(TerminalRoute(
            program: "ghostty", bundleIdentifier: "com.mitchellh.ghostty",
            tty: "/dev/ttys003", ghosttySurfaceID: "S1"
        )))
    }

    @Test("Claude Desktop keeps the engine PID and the requested session variable")
    func claudeDesktop() {
        let context = resolve(
            [
                entry(80, parent: 70, "claude"),
                entry(70, parent: 60, "disclaimer"),
                entry(60, parent: 1, "Claude"),
            ],
            environment: [
                "__CFBundleIdentifier": "com.anthropic.claudefordesktop",
                "CLAUDE_CODE_HOST_SESSION_ID": "local_1", "CLAUDE_CODE_MESSAGING_TOKEN": "private",
            ],
            forwarding: ["CLAUDE_CODE_HOST_SESSION_ID", "NOT_SET"],
            // The engine ships as an app bundle of its own, which must not be mistaken for the host app.
            apps: [80: "com.anthropic.claude-code", 60: "com.anthropic.claudefordesktop"]
        )
        #expect(context.hostPID == 80)
        #expect(context.environment == ["CLAUDE_CODE_HOST_SESSION_ID": "local_1"])
        #expect(context.defaultFocusTarget == .desktopApp(bundleIdentifier: "com.anthropic.claudefordesktop"))
    }

    @Test("Codex Desktop strips __CFBundleIdentifier, so the app comes from the ancestry")
    func codexDesktop() {
        let context = resolve(
            [
                entry(80, parent: 70, "codex"),
                entry(70, parent: 60, "Codex (Aperitif)"),
                entry(60, parent: 1, "ChatGPT"),
            ],
            apps: [80: "com.openai.codex.cli", 60: "com.openai.codex"]
        )
        #expect(context.hostPID == 80)
        #expect(context.defaultFocusTarget == .desktopApp(bundleIdentifier: "com.openai.codex"))
    }

    @Test("tmux: the server is not an app, so the inherited variable is used")
    func tmux() {
        let context = resolve(
            [
                entry(80, parent: 70, "codex", tty: "/dev/ttys009"),
                entry(70, parent: 60, "zsh", tty: "/dev/ttys009"),
                entry(60, parent: 1, "tmux"),
            ],
            environment: [
                "TERM_PROGRAM": "tmux", "TMUX": "/tmp/tmux-501/work,60,0", "TMUX_PANE": "%7",
                "__CFBundleIdentifier": "com.googlecode.iterm2",
            ]
        )
        #expect(context.defaultFocusTarget == .terminal(TerminalRoute(
            program: "tmux", bundleIdentifier: "com.googlecode.iterm2", tty: "/dev/ttys009",
            tmuxPane: "%7", tmuxSocket: "/tmp/tmux-501/work"
        )))
    }

    @Test("an orphaned host is not mistaken for the app it runs in")
    func orphanedHost() {
        let context = resolve([entry(80, parent: 1, "claude")], apps: [80: "com.anthropic.claude-code"])
        #expect(context.hostPID == 80)
        #expect(context.bundleIdentifier == nil)
        #expect(context.defaultFocusTarget == nil)
    }

    @Test("reports no host when only shells or launchd are above the hook")
    func noHost() {
        #expect(resolve([]).hostPID == nil)
        let shellOnly = resolve([entry(90, parent: 1, "zsh", tty: "/dev/ttys001")])
        #expect(shellOnly.hostPID == nil)
    }
}
