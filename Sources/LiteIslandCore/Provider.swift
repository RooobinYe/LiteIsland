import Foundation

/// Wire envelope sent one-way from liteisland-bridge (or Pi extension) to LiteIsland.
/// The JSON encoding is specified by `HookWire` in LiteIslandTransport.
public struct RawHookEnvelope: Codable, Sendable, Hashable {
    public let agent: AgentKind
    public let eventName: String
    /// When the hook fired, stamped by the sender (not when LiteIsland received it).
    public let capturedAt: Date
    /// The agent's hook payload, verbatim. May be empty or malformed JSON.
    public let payloadJSON: String
    public let capturedFocus: FocusTarget?

    public init(
        agent: AgentKind,
        eventName: String,
        capturedAt: Date = Date(),
        payloadJSON: String,
        capturedFocus: FocusTarget? = nil
    ) {
        self.agent = agent
        self.eventName = eventName
        self.capturedAt = capturedAt
        self.payloadJSON = payloadJSON
        self.capturedFocus = capturedFocus
    }
}

/// Emitted when a provider encounters an unknown event or unexpected payload shape
/// from an updated upstream agent, surfacing schema drift immediately.
public struct SchemaDriftEvent: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public let agent: AgentKind
    public let eventName: String
    /// Names the unexpected field or event. Never includes payload values, which may be private.
    public let detail: String
    public let observedAt: Date

    public init(
        id: UUID = UUID(),
        agent: AgentKind,
        eventName: String,
        detail: String,
        observedAt: Date = Date()
    ) {
        self.id = id
        self.agent = agent
        self.eventName = eventName
        self.detail = detail
        self.observedAt = observedAt
    }
}

/// Contract implemented by each autonomous agent provider actor.
public protocol SessionProvider: Sendable {
    var agent: AgentKind { get }

    /// Ingest a raw event belonging to this agent. Events are delivered one at a time across
    /// all providers, so return promptly and move slow work (file reads) off this call.
    func ingest(_ envelope: RawHookEnvelope) async

    /// Stream of immutable session projections owned by this provider.
    func snapshots() async -> AsyncStream<[SessionCard]>

    /// Stream of schema drift noticed while ingesting. Kept apart from `snapshots()` because
    /// drift is a diagnostic about the agent's payload format, not session state.
    func driftEvents() async -> AsyncStream<SchemaDriftEvent>
}
