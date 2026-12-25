import Foundation

/// Display identity of the 4 deeply supported agent ecosystems.
/// Core, Chrome, and UI may use this ONLY for presentation (label/icon),
/// never for agent-specific lifecycle branching.
public enum AgentKind: String, Codable, Sendable, CaseIterable, Hashable {
    case claude
    case codex
    case antigravity
    case pi

    public var displayName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .pi: "Pi"
        }
    }
}

/// Normalized lifecycle phase projected by a provider's private state machine.
public enum SessionPhase: String, Codable, Sendable, Hashable {
    case thinking
    case waiting
    case done
    case error

    public var isActive: Bool {
        self == .thinking || self == .waiting
    }
}

/// One exchange per card: latest user prompt + latest assistant reply summary.
public struct SessionExchange: Codable, Sendable, Hashable {
    public var prompt: String?
    public var replySummary: String?

    public init(prompt: String? = nil, replySummary: String? = nil) {
        self.prompt = prompt
        self.replySummary = replySummary
    }
}

/// Deterministic jump target captured at hook/event time rather than guessed on click.
public enum FocusTarget: Codable, Sendable, Hashable {
    case desktopApp(bundleIdentifier: String, windowHint: String? = nil)
    case terminal(TerminalRoute)

    // Encoded flat as {"kind": "terminal", "tty": ...} so that non-Swift senders
    // (the Pi TypeScript extension) can produce it by hand.
    private enum CodingKeys: String, CodingKey {
        case kind, bundleIdentifier, windowHint
    }

    private enum Kind: String, Codable {
        case desktopApp, terminal
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .desktopApp:
            self = .desktopApp(
                bundleIdentifier: try container.decode(String.self, forKey: .bundleIdentifier),
                windowHint: try container.decodeIfPresent(String.self, forKey: .windowHint)
            )
        case .terminal:
            self = .terminal(try TerminalRoute(from: decoder))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .desktopApp(bundleIdentifier, windowHint):
            try container.encode(Kind.desktopApp, forKey: .kind)
            try container.encode(bundleIdentifier, forKey: .bundleIdentifier)
            try container.encodeIfPresent(windowHint, forKey: .windowHint)
        case let .terminal(route):
            try container.encode(Kind.terminal, forKey: .kind)
            try route.encode(to: encoder)
        }
    }
}

public struct TerminalRoute: Codable, Sendable, Hashable {
    /// `TERM_PROGRAM`. Reads "tmux" inside tmux, so prefer `bundleIdentifier` for the outer app.
    public var program: String?
    /// Bundle identifier of the app hosting the terminal, when the environment exposes it.
    public var bundleIdentifier: String?
    /// Device path of the agent's controlling terminal, e.g. `/dev/ttys003`.
    public var tty: String?
    public var tmuxPane: String?
    /// Socket path of the tmux server owning `tmuxPane` (needed for non-default servers).
    public var tmuxSocket: String?
    public var ghosttySurfaceID: String?
    /// PID of the long-lived agent process, never the transient shell that ran the hook.
    public var hostPID: Int32?

    public init(
        program: String? = nil,
        bundleIdentifier: String? = nil,
        tty: String? = nil,
        tmuxPane: String? = nil,
        tmuxSocket: String? = nil,
        ghosttySurfaceID: String? = nil,
        hostPID: Int32? = nil
    ) {
        self.program = program
        self.bundleIdentifier = bundleIdentifier
        self.tty = tty
        self.tmuxPane = tmuxPane
        self.tmuxSocket = tmuxSocket
        self.ghosttySurfaceID = ghosttySurfaceID
        self.hostPID = hostPID
    }
}

/// Immutable display projection emitted by an autonomous provider.
public struct SessionCard: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let agent: AgentKind
    public var title: String
    public var modelLabel: String?
    public var phase: SessionPhase
    public var exchange: SessionExchange
    public var focusTarget: FocusTarget?
    public var updatedAt: Date

    public init(
        id: String,
        agent: AgentKind,
        title: String,
        modelLabel: String? = nil,
        phase: SessionPhase,
        exchange: SessionExchange = .init(),
        focusTarget: FocusTarget? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.agent = agent
        self.title = title
        self.modelLabel = modelLabel
        self.phase = phase
        self.exchange = exchange
        self.focusTarget = focusTarget
        self.updatedAt = updatedAt
    }
}
