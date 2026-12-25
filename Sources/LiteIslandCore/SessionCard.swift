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

    /// SF Symbol standing in for the agent's logo.
    public var symbolName: String {
        switch self {
        case .claude: "asterisk"
        case .codex: "terminal"
        case .antigravity: "atom"
        case .pi: "function"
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
    /// - Parameters:
    ///   - windowHint: Text that the title of the right window contains.
    ///   - deepLink: Opens the exact conversation, which makes a window hint unnecessary.
    case desktopApp(bundleIdentifier: String, windowHint: String? = nil, deepLink: DeepLink? = nil)
    case terminal(TerminalRoute)
}

/// See `HookContext` for the meaning of each field.
public struct TerminalRoute: Codable, Sendable, Hashable {
    public var program: String?
    public var bundleIdentifier: String?
    public var tty: String?
    public var tmuxPane: String?
    public var tmuxSocket: String?

    public init(
        program: String? = nil,
        bundleIdentifier: String? = nil,
        tty: String? = nil,
        tmuxPane: String? = nil,
        tmuxSocket: String? = nil
    ) {
        self.program = program
        self.bundleIdentifier = bundleIdentifier
        self.tty = tty
        self.tmuxPane = tmuxPane
        self.tmuxSocket = tmuxSocket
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
