import Foundation
import LiteIslandCore

/// Stands in for a real provider while replaying a demo fixture. Its payloads describe cards
/// directly, so the island can be developed without any agent's event format.
///
/// An event named `card` adds or updates a session; `end` removes it.
actor FixtureProvider: SessionProvider {
    private struct Payload: Decodable {
        let id: String
        var title: String?
        var sessionTitle: String?
        var model: String?
        var phase: SessionPhase?
        var prompt: String?
        var reply: String?
    }

    nonisolated let agent: AgentKind
    private var cards: [String: SessionCard] = [:]
    private let stream: AsyncStream<[SessionCard]>
    private let continuation: AsyncStream<[SessionCard]>.Continuation

    init(agent: AgentKind) {
        self.agent = agent
        (stream, continuation) = AsyncStream.makeStream()
    }

    func ingest(_ envelope: RawHookEnvelope) {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: Data(envelope.payloadJSON.utf8))
        else { return }
        // Card IDs are unique across agents, session IDs in a fixture need not be.
        let id = "\(agent.rawValue)-\(payload.id)"
        switch envelope.eventName {
        case "card":
            let phase = payload.phase ?? .thinking
            cards[id] = SessionCard(
                id: id,
                agent: agent,
                title: payload.title ?? "Untitled",
                sessionTitle: payload.sessionTitle,
                modelLabel: payload.model,
                phase: phase,
                exchange: SessionExchange(prompt: payload.prompt, replySummary: payload.reply),
                focusTarget: envelope.context?.defaultFocusTarget,
                // The recording is old, and resting cards expire.
                updatedAt: .now,
                finishedAt: phase.isActive || phase == .stopped ? nil : .now
            )
        case "end":
            cards[id] = nil
        default:
            return
        }
        continuation.yield(Array(cards.values))
    }

    /// Supports a single consumer.
    func snapshots() -> AsyncStream<[SessionCard]> { stream }

    func driftEvents() -> AsyncStream<SchemaDriftEvent> {
        AsyncStream { $0.finish() }
    }
}
