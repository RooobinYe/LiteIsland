import LiteIslandCore

/// Delivers envelopes to the provider registered for their agent.
public struct EventRouter: Sendable {
    private let providers: [AgentKind: any SessionProvider]

    /// Expects at most one provider per agent.
    public init(providers: [any SessionProvider]) {
        self.providers = Dictionary(uniqueKeysWithValues: providers.map { ($0.agent, $0) })
    }

    /// Returns false if no provider is registered for the envelope's agent.
    @discardableResult
    public func dispatch(_ envelope: RawHookEnvelope) async -> Bool {
        guard let provider = providers[envelope.agent] else { return false }
        await provider.ingest(envelope)
        return true
    }
}
