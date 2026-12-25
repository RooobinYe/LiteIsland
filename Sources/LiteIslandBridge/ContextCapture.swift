import Darwin
import Foundation
import LiteIslandCore

/// Captures a `HookContext` from the environment and process ancestry, without knowing
/// anything about specific agents.
enum ContextCapture {
    /// - Parameter variables: Extra environment variables to forward verbatim.
    static func current(forwarding variables: [String]) -> HookContext {
        resolve(
            process: ProcessEntry(pid: getpid()),
            ancestors: ProcessEntry.ancestors(of: getpid()),
            environment: ProcessInfo.processInfo.environment,
            cwd: FileManager.default.currentDirectoryPath,
            forwarding: variables,
            bundleIdentifier: ProcessEntry.bundleIdentifier(of:)
        )
    }

    private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "fish", "ksh", "csh", "tcsh"]

    static func resolve(
        process: ProcessEntry?,
        ancestors: [ProcessEntry],
        environment: [String: String],
        cwd: String,
        forwarding variables: [String],
        bundleIdentifier: (Int32) -> String?
    ) -> HookContext {
        let environment = environment.filter { !$0.value.isEmpty }

        // Agents usually run hooks through `sh -c`, so the direct parent may be a shell that
        // exits right after us. The host is the first ancestor that is not a shell.
        let hostIndex = ancestors.firstIndex { !shells.contains($0.name) }
        let host = hostIndex.map { ancestors[$0] }

        // The hook may be detached from the terminal its host runs in, so take the TTY of the
        // first process on the path to the host that has one.
        let pathToHost = [process].compactMap(\.self) + ancestors.prefix((hostIndex ?? -1) + 1)
        let tty = pathToHost.lazy.compactMap(\.tty).first

        // The app is the ancestor launched by launchd. Prefer it to __CFBundleIdentifier, which
        // some apps strip and which tmux servers inherit from wherever they were first started.
        // Without an app at the root (tmux, launchd jobs) the variable is the only source. A host
        // directly under launchd is an orphan, whose own bundle says nothing about where it runs.
        var app: String?
        if let root = ancestors.last, root.parentPID == 1, root != host {
            app = bundleIdentifier(root.pid)
        }

        let forwarded = environment.filter { variables.contains($0.key) }
        return HookContext(
            hostPID: host?.pid,
            cwd: cwd,
            bundleIdentifier: app ?? environment["__CFBundleIdentifier"],
            tty: tty,
            terminalProgram: environment["TERM_PROGRAM"],
            tmuxPane: environment["TMUX_PANE"],
            // TMUX is "<socket path>,<server pid>,<session index>".
            tmuxSocket: environment["TMUX"]?.split(separator: ",").first.map(String.init),
            ghosttySurfaceID: environment["GHOSTTY_SURFACE_ID"],
            environment: forwarded.isEmpty ? nil : forwarded
        )
    }
}
