import Foundation
import LiteIslandCore

/// Conversations in Antigravity.
///
/// One process of the app runs all of them, so its exit ends every card. Antigravity resumes turns
/// that were cut off by it, and their cards return with the next hook.
public actor AntigravityProvider: SessionProvider {
    public nonisolated let agent = AgentKind.antigravity

    /// How long a turn may stay silent. No hook fires while the model reasons, a tool runs, or the
    /// user is asked for an approval. Nor does one if the user interrupts the turn, which leaves
    /// its card `.thinking` until the next prompt or this limit.
    private let silenceLimit: Duration

    private var sessions: [String: AntigravitySession] = [:]
    private var exitWatchers: [Int32: ProcessExitWatcher] = [:]
    /// Pending work per session, replaced by its next event.
    private var transcriptReads: [String: Task<Void, Never>] = [:]
    private var silenceTimers: [String: Task<Void, Never>] = [:]
    private var lastCards: [SessionCard] = []
    private var reportedDrift: Set<[String]> = []

    private let cards: (stream: AsyncStream<[SessionCard]>, continuation: AsyncStream<[SessionCard]>.Continuation)
    private let drift: (stream: AsyncStream<SchemaDriftEvent>, continuation: AsyncStream<SchemaDriftEvent>.Continuation)

    public init(silenceLimit: Duration = .seconds(30 * 60)) {
        self.silenceLimit = silenceLimit
        cards = AsyncStream.makeStream()
        drift = AsyncStream.makeStream()
    }

    /// Supports a single consumer.
    public func snapshots() -> AsyncStream<[SessionCard]> { cards.stream }

    /// Supports a single consumer.
    public func driftEvents() -> AsyncStream<SchemaDriftEvent> { drift.stream }

    public func ingest(_ envelope: RawHookEnvelope) {
        guard let event = AntigravityEvent(envelope, reportDrift: { report($0, in: envelope) }) else { return }
        if let root = event.rootConversationID {
            // A subagent has no card, but shows that the conversation it works for is alive.
            if let session = sessions[root] { restartSilenceTimer(for: session) }
            return
        }
        let id = event.conversationID
        if sessions[id] == nil {
            sessions[id] = AntigravitySession(startingWith: event)
        } else {
            sessions[id]?.apply(event)
        }
        guard let session = sessions[id] else { return }
        watchProcess(of: session)
        restartSilenceTimer(for: session)
        readTranscript(of: session)
        publish()
    }

    private func publish() {
        let current = sessions.values.map(\.card).sorted { $0.id < $1.id }
        guard current != lastCards else { return }
        lastCards = current
        cards.continuation.yield(current)
    }

    /// Reports each kind of drift once, rather than with every event that has it.
    private func report(_ detail: String, in envelope: RawHookEnvelope) {
        guard reportedDrift.insert([envelope.eventName, detail]).inserted else { return }
        drift.continuation.yield(SchemaDriftEvent(agent: agent, eventName: envelope.eventName, detail: detail))
    }

    // MARK: - Liveness

    private func watchProcess(of session: AntigravitySession) {
        guard let pid = session.hostPID, exitWatchers[pid] == nil else { return }
        exitWatchers[pid] = ProcessExitWatcher(pid: pid) { [weak self] in
            Task { await self?.processExited(pid) }
        }
    }

    private func processExited(_ pid: Int32) {
        exitWatchers[pid] = nil
        // A conversation that already goes on in a new process has its PID by now.
        for id in sessions.filter({ $0.value.hostPID == pid }).keys {
            sessions[id] = nil
            transcriptReads.removeValue(forKey: id)?.cancel()
            silenceTimers.removeValue(forKey: id)?.cancel()
        }
        publish()
    }

    private func restartSilenceTimer(for session: AntigravitySession) {
        silenceTimers.removeValue(forKey: session.id)?.cancel()
        guard session.phase == .thinking else { return }
        silenceTimers[session.id] = Task { [weak self, silenceLimit, id = session.id] in
            try? await Task.sleep(for: silenceLimit)
            await self?.settle(id)
        }
    }

    private func settle(_ id: String) {
        guard !Task.isCancelled else { return }
        sessions[id]?.settle(at: .now)
        publish()
    }

    // MARK: - Transcript

    private func readTranscript(of session: AntigravitySession) {
        transcriptReads.removeValue(forKey: session.id)?.cancel()
        guard let path = session.transcriptPath else { return }
        transcriptReads[session.id] = Task { [weak self, id = session.id] in
            let excerpt = await AntigravityTranscript.read(path: path)
            await self?.enrich(id, with: excerpt)
        }
    }

    private func enrich(_ id: String, with excerpt: AntigravityTranscript.Excerpt) {
        // A later event knows better.
        guard !Task.isCancelled else { return }
        sessions[id]?.enrich(with: excerpt)
        publish()
    }
}
