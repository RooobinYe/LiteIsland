import Foundation
import LiteIslandCore

/// Sessions of Claude Code, whether they run in a terminal or in Claude Desktop's Code tab.
///
/// Both run the same engine with the same hooks, one process per session.
public actor ClaudeProvider: SessionProvider, SessionTracking {
    public nonisolated let agent = AgentKind.claude
    var store: SessionStore<ClaudeSession>

    public init(silenceLimit: Duration = .seconds(30 * 60)) {
        store = SessionStore(silenceLimit: silenceLimit)
    }

    /// Supports a single consumer.
    public func snapshots() -> AsyncStream<[SessionCard]> { store.cards.stream }

    /// Supports a single consumer.
    public func driftEvents() -> AsyncStream<SchemaDriftEvent> { store.drift.stream }

    public func ingest(_ envelope: RawHookEnvelope) {
        guard let event = ClaudeEvent(envelope, reportDrift: { report($0, in: envelope) }) else { return }
        let id = event.sessionID
        if event.hook == .sessionEnd {
            // Claude Desktop may already have started a new process for the same conversation.
            guard let session = store.sessions[id], event.hostPID == nil || event.hostPID == session.hostPID
            else { return }
            remove(id)
        } else {
            guard let session = apply(event, to: id) else { return }
            readTranscript(of: session, after: event)
        }
        publish()
    }

    /// Fills in what the event did not carry: the title of the conversation, replies in the middle of
    /// a turn, the model on older versions, and the prompt if LiteIsland was started after it.
    private func readTranscript(of session: ClaudeSession, after event: ClaudeEvent) {
        cancelTranscriptRead(for: session.id)
        guard event.subagentID == nil, let path = session.transcriptPath else { return }
        let hasReply = event.reply != nil, hasModel = event.model != nil
        readTranscript(for: session.id) { [promptID = session.promptID] in
            var excerpt = await ClaudeTranscript.read(path: path, promptID: promptID)
            // The transcript may lag behind the hook.
            if hasReply { excerpt.reply = nil }
            if hasModel { excerpt.model = nil }
            return excerpt
        } enrich: { $0.enrich(with: $1) }
    }
}
