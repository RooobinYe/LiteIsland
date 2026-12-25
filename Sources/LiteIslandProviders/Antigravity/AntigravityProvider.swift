import Foundation
import LiteIslandCore

/// Conversations in Antigravity.
///
/// One process of the app runs all of them, so its exit ends every card. Antigravity resumes turns
/// that were cut off by it, and their cards return with the next hook.
public actor AntigravityProvider: SessionProvider, SessionTracking {
    public nonisolated let agent = AgentKind.antigravity
    var store: SessionStore<AntigravitySession>

    /// - Parameter silenceLimit: No hook fires while the model reasons, a tool runs, or the user is
    ///   asked for an approval. Nor does one if the user interrupts the turn, which leaves its card
    ///   `.thinking` until the next prompt or this limit.
    public init(silenceLimit: Duration = .seconds(30 * 60)) {
        store = SessionStore(silenceLimit: silenceLimit)
    }

    /// Supports a single consumer.
    public func snapshots() -> AsyncStream<[SessionCard]> { store.cards.stream }

    /// Supports a single consumer.
    public func driftEvents() -> AsyncStream<SchemaDriftEvent> { store.drift.stream }

    public func ingest(_ envelope: RawHookEnvelope) {
        guard let event = AntigravityEvent(envelope, reportDrift: { report($0, in: envelope) }) else { return }
        if let root = event.rootConversationID {
            // A subagent has no card, but shows that the conversation it works for is alive.
            if let session = store.sessions[root] { restartSilenceTimer(for: session) }
            return
        }
        guard let session = apply(event, to: event.conversationID) else { return }
        if let path = session.transcriptPath {
            readTranscript(for: session.id) { await AntigravityTranscript.read(path: path) }
                enrich: { $0.enrich(with: $1) }
        }
        publish()
    }
}
