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

    /// The agent's logo, or nil where `symbolName` stands in for it.
    public var logo: AgentLogo? {
        switch self {
        case .claude: Self.claudeLogo
        case .antigravity: Self.antigravityLogo
        case .codex, .pi: nil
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

    private static let claudeLogo = AgentLogo(color: "#D97757", path: "m4.7144 15.9555 4.7174-2.6471.079-.2307-.079-.1275h-.2307l-.7893-.0486-2.6956-.0729-2.3375-.0971-2.2646-.1214-.5707-.1215-.5343-.7042.0546-.3522.4797-.3218.686.0608 1.5179.1032 2.2767.1578 1.6514.0972 2.4468.255h.3886l.0546-.1579-.1336-.0971-.1032-.0972L6.973 9.8356l-2.55-1.6879-1.3356-.9714-.7225-.4918-.3643-.4614-.1578-1.0078.6557-.7225.8803.0607.2246.0607.8925.686 1.9064 1.4754 2.4893 1.8336.3643.3035.1457-.1032.0182-.0728-.164-.2733-1.3539-2.4467-1.445-2.4893-.6435-1.032-.17-.6194c-.0607-.255-.1032-.4674-.1032-.7285L6.287.1335 6.6997 0l.9957.1336.419.3642.6192 1.4147 1.0018 2.2282 1.5543 3.0296.4553.8985.2429.8318.091.255h.1579v-.1457l.1275-1.706.2368-2.0947.2307-2.6957.0789-.7589.3764-.9107.7468-.4918.5828.2793.4797.686-.0668.4433-.2853 1.8517-.5586 2.9021-.3643 1.9429h.2125l.2429-.2429.9835-1.3053 1.6514-2.0643.7286-.8196.85-.9046.5464-.4311h1.0321l.759 1.1293-.34 1.1657-1.0625 1.3478-.8804 1.1414-1.2628 1.7-.7893 1.36.0729.1093.1882-.0183 2.8535-.607 1.5421-.2794 1.8396-.3157.8318.3886.091.3946-.3278.8075-1.967.4857-2.3072.4614-3.4364.8136-.0425.0304.0486.0607 1.5482.1457.6618.0364h1.621l3.0175.2247.7892.522.4736.6376-.079.4857-1.2142.6193-1.6393-.3886-3.825-.9107-1.3113-.3279h-.1822v.1093l1.0929 1.0686 2.0035 1.8092 2.5075 2.3314.1275.5768-.3218.4554-.34-.0486-2.2039-1.6575-.85-.7468-1.9246-1.621h-.1275v.17l.4432.6496 2.3436 3.5214.1214 1.0807-.17.3521-.6071.2125-.6679-.1214-1.3721-1.9246L14.38 17.959l-1.1414-1.9428-.1397.079-.674 7.2552-.3156.3703-.7286.2793-.6071-.4614-.3218-.7468.3218-1.4753.3886-1.9246.3157-1.53.2853-1.9004.17-.6314-.0121-.0425-.1397.0182-1.4328 1.9672-2.1796 2.9446-1.7243 1.8456-.4128.164-.7164-.3704.0667-.6618.4008-.5889 2.386-3.0357 1.4389-1.882.929-1.0868-.0062-.1579h-.0546l-6.3385 4.1164-1.1293.1457-.4857-.4554.0607-.7467.2307-.2429 1.9064-1.3114Z")

    /// The mark that Antigravity draws itself, in the main color of its icon.
    private static let antigravityLogo = AgentLogo(color: "#3186FF", path: "M21.345 22.112C22.629 23.076 24.555 22.433 22.79 20.668C17.493 15.531 18.616 1.406 12.035 1.406C5.454 1.406 6.578 15.531 1.281 20.668C-0.645 22.594 1.441 23.076 2.725 22.112C7.701 18.742 7.38 12.803 12.035 12.803C16.69 12.803 16.369 18.742 21.345 22.112Z")
}

public struct AgentLogo: Sendable {
    /// The brand's own color, as in CSS.
    public let color: String
    /// SVG path data in a 24 by 24 box.
    public let path: String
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
public enum FocusTarget: Sendable, Hashable {
    /// - Parameters:
    ///   - windowHint: Text that the title of the right window contains.
    ///   - deepLink: Opens the exact conversation, which makes a window hint unnecessary.
    case desktopApp(bundleIdentifier: String, windowHint: String? = nil, deepLink: DeepLink? = nil)
    /// The TTY identifies the tab or split within the terminal.
    case terminal(bundleIdentifier: String, tty: String)
}

/// Immutable display projection emitted by an autonomous provider.
public struct SessionCard: Identifiable, Sendable, Hashable {
    public let id: String
    public let agent: AgentKind
    public var title: String
    public var modelLabel: String?
    public var phase: SessionPhase
    public var exchange: SessionExchange
    public var focusTarget: FocusTarget?
    /// When the session last changed its phase or got a prompt. A resting card expires by it.
    public var updatedAt: Date
    /// When the agent finished its turn by itself, successfully or not. Nil while it is active, and
    /// if the user cut the turn short.
    public var finishedAt: Date?

    public init(
        id: String,
        agent: AgentKind,
        title: String,
        modelLabel: String? = nil,
        phase: SessionPhase,
        exchange: SessionExchange = .init(),
        focusTarget: FocusTarget? = nil,
        updatedAt: Date = Date(),
        finishedAt: Date? = nil
    ) {
        self.id = id
        self.agent = agent
        self.title = title
        self.modelLabel = modelLabel
        self.phase = phase
        self.exchange = exchange
        self.focusTarget = focusTarget
        self.updatedAt = updatedAt
        self.finishedAt = finishedAt
    }
}
