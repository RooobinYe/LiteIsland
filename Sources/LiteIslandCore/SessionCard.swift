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

    /// The agent's logo, or nil where `logoImage` or `symbolName` stands in for it.
    public var logo: AgentLogo? {
        switch self {
        case .claude: Self.claudeLogo
        case .codex: Self.codexLogo
        case .antigravity: nil
        case .pi: Self.piLogo
        }
    }

    /// PNG of a logo that a path and a color cannot show.
    public var logoImage: Data? {
        switch self {
        case .antigravity: Data(base64Encoded: Self.antigravityLogo)
        case .claude, .codex, .pi: nil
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
    private static let piLogo = AgentLogo(color: "#F09082", path: "M2 2H17V12H12V7H2Z", others: [
        AgentLogo(color: "#4D9ABF", path: "M2 7H7V12H12V17H7V22H2Z"), AgentLogo(color: "#F1BE58", path: "M17 12H22V22H17Z"),
    ])

    /// The mark that Codex Desktop draws itself, in the main color of its icon.
    private static let codexLogo = AgentLogo(color: "#6876FE", path: "M16.848 14.063C17.382 14.063 17.815 14.496 17.815 15.03C17.815 15.564 17.382 15.997 16.848 15.997H13.212C12.677 15.997 12.244 15.564 12.244 15.03C12.245 14.496 12.678 14.063 13.212 14.063H16.848ZM7.26 8.141C7.718 7.866 8.312 8.015 8.587 8.473L10.405 11.503C10.588 11.809 10.589 12.192 10.405 12.499L8.587 15.528C8.312 15.986 7.718 16.135 7.26 15.861C6.802 15.586 6.653 14.991 6.928 14.533L8.446 12L6.928 9.467C6.653 9.009 6.802 8.415 7.26 8.141ZM10.548 0C12.168 0 13.653 0.589 14.798 1.56C15.178 1.491 15.571 1.453 15.97 1.453C19.602 1.454 22.546 4.399 22.547 8.031C22.547 8.43 22.507 8.821 22.439 9.2C23.411 10.346 24 11.832 24 13.453C23.999 16.307 22.181 18.732 19.643 19.643C18.732 22.182 16.307 24 13.453 24C11.833 24 10.348 23.411 9.202 22.439C8.823 22.507 8.43 22.547 8.031 22.547C4.399 22.546 1.455 19.601 1.455 15.969C1.455 15.569 1.492 15.178 1.561 14.798C0.658 13.733 0.086 12.374 0.01 10.886L0 10.547C0 7.694 1.817 5.265 4.355 4.354C5.267 1.816 7.695 0 10.548 0ZM10.548 1.932C8.4 1.932 6.589 3.391 6.058 5.375C5.969 5.708 5.708 5.969 5.375 6.058C3.392 6.589 1.932 8.399 1.932 10.547C1.932 11.83 2.452 12.992 3.294 13.834C3.537 14.078 3.631 14.433 3.543 14.766C3.44 15.15 3.385 15.553 3.385 15.969C3.386 18.535 5.465 20.615 8.031 20.615C8.447 20.615 8.852 20.561 9.236 20.459L9.362 20.433C9.656 20.396 9.953 20.495 10.166 20.707C11.008 21.549 12.17 22.068 13.453 22.068C15.601 22.068 17.411 20.608 17.942 18.625L17.983 18.503C18.097 18.229 18.333 18.02 18.625 17.942C20.608 17.411 22.069 15.601 22.07 13.453C22.07 12.17 21.549 11.008 20.707 10.166C20.464 9.923 20.37 9.567 20.459 9.234C20.561 8.85 20.616 8.446 20.616 8.031C20.616 5.465 18.534 3.386 15.969 3.385C15.553 3.385 15.148 3.439 14.764 3.541C14.432 3.63 14.077 3.535 13.834 3.293C13.045 2.504 11.975 1.997 10.788 1.936L10.548 1.932Z")

    /// The mark that Antigravity draws itself, 64 pixels wide. Its colors are blurred into each other,
    /// which macOS ignores in an SVG.
    private static let antigravityLogo = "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"
}

public struct AgentLogo: Sendable {
    /// The brand's own color, as in CSS.
    public let color: String
    /// SVG path data in a 24 by 24 box.
    public let path: String
    /// The other parts of a logo with several colors.
    public var others: [AgentLogo] = []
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
