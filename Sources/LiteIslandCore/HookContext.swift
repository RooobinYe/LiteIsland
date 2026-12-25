/// Where a hook fired from, as raw facts captured by the sender at hook time.
///
/// Every field is optional: each agent exposes a different subset, and a non-Swift sender
/// (the Pi extension) fills in only what it knows.
public struct HookContext: Codable, Sendable, Hashable {
    /// PID of the long-lived process that fired the hook, never the transient shell running it.
    /// Desktop apps may serve several sessions from one such process.
    public var hostPID: Int32?
    public var cwd: String?
    /// The app the agent runs in: a terminal, an editor, or the agent's own desktop app.
    public var bundleIdentifier: String?
    /// Device path of the agent's controlling terminal, e.g. `/dev/ttys003`.
    public var tty: String?
    /// `TERM_PROGRAM`. Reads "tmux" inside tmux, so prefer `bundleIdentifier` for the outer app.
    public var terminalProgram: String?
    public var tmuxPane: String?
    /// Socket path of the tmux server owning `tmuxPane` (needed for non-default servers).
    public var tmuxSocket: String?
    /// `GHOSTTY_SURFACE_ID`. Not a jump target: Ghostty's scripting interface uses different IDs
    /// and finds a tab by `tty` instead.
    public var ghosttySurfaceID: String?
    /// Agent-specific variables that the provider's installer asked for with `--capture-env`.
    public var environment: [String: String]?

    public init(
        hostPID: Int32? = nil,
        cwd: String? = nil,
        bundleIdentifier: String? = nil,
        tty: String? = nil,
        terminalProgram: String? = nil,
        tmuxPane: String? = nil,
        tmuxSocket: String? = nil,
        ghosttySurfaceID: String? = nil,
        environment: [String: String]? = nil
    ) {
        self.hostPID = hostPID
        self.cwd = cwd
        self.bundleIdentifier = bundleIdentifier
        self.tty = tty
        self.terminalProgram = terminalProgram
        self.tmuxPane = tmuxPane
        self.tmuxSocket = tmuxSocket
        self.ghosttySurfaceID = ghosttySurfaceID
        self.environment = environment
    }

    /// The jump target implied by these facts alone. Providers that know a more precise one,
    /// such as an exact desktop conversation, override it.
    public var defaultFocusTarget: FocusTarget? {
        if tty != nil || tmuxPane != nil {
            return .terminal(TerminalRoute(
                program: terminalProgram,
                bundleIdentifier: bundleIdentifier,
                tty: tty,
                tmuxPane: tmuxPane,
                tmuxSocket: tmuxSocket
            ))
        }
        return bundleIdentifier.map { .desktopApp(bundleIdentifier: $0) }
    }
}
