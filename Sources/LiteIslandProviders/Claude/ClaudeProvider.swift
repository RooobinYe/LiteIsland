import Foundation
import LiteIslandCore

/// Sessions of Claude Code, whether they run in a terminal or in Claude Desktop's Code tab.
///
/// Both run the same engine with the same hooks, one process per session.
public actor ClaudeProvider: SessionProvider {
    public nonisolated let agent = AgentKind.claude

    /// How long a turn may stay silent. Reasoning and single tool calls can take many minutes, and a
    /// session whose process has died is noticed right away, so this only catches lost events.
    private let silenceLimit: Duration

    private var sessions: [String: ClaudeSession] = [:]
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
        guard let event = ClaudeEvent(envelope, reportDrift: { report($0, in: envelope) }) else { return }
        let id = event.sessionID
        if event.hook == .sessionEnd {
            // Claude Desktop may already have started a new process for the same conversation.
            guard let session = sessions[id], event.hostPID == nil || event.hostPID == session.hostPID else { return }
            remove(id)
        } else {
            if sessions[id] == nil {
                sessions[id] = ClaudeSession(startingWith: event)
            } else {
                sessions[id]?.apply(event)
            }
            guard let session = sessions[id] else { return }
            watchProcess(of: session)
            restartSilenceTimer(for: session)
            readTranscript(of: session, after: event)
        }
        publish()
    }

    private func publish() {
        let current = sessions.values.filter { !$0.isHidden }.map(\.card).sorted { $0.id < $1.id }
        guard current != lastCards else { return }
        lastCards = current
        cards.continuation.yield(current)
    }

    private func remove(_ id: String) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        transcriptReads.removeValue(forKey: id)?.cancel()
        silenceTimers.removeValue(forKey: id)?.cancel()
        if let pid = session.hostPID { stopWatching(pid) }
    }

    /// Reports each kind of drift once, rather than with every event that has it.
    private func report(_ detail: String, in envelope: RawHookEnvelope) {
        guard reportedDrift.insert([envelope.eventName, detail]).inserted else { return }
        drift.continuation.yield(SchemaDriftEvent(agent: agent, eventName: envelope.eventName, detail: detail))
    }

    // MARK: - Liveness

    private func watchProcess(of session: ClaudeSession) {
        guard let pid = session.hostPID, exitWatchers[pid] == nil else { return }
        exitWatchers[pid] = ProcessExitWatcher(pid: pid) { [weak self] in
            Task { await self?.processExited(pid) }
        }
    }

    /// A session that moved on to a new process leaves its old watcher behind until that one exits.
    private func stopWatching(_ pid: Int32) {
        guard !sessions.values.contains(where: { $0.hostPID == pid }) else { return }
        exitWatchers[pid] = nil
    }

    private func processExited(_ pid: Int32) {
        exitWatchers[pid] = nil
        for session in sessions.values where session.hostPID == pid { remove(session.id) }
        publish()
    }

    private func restartSilenceTimer(for session: ClaudeSession) {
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

    /// Fills in what the event did not carry: replies in the middle of a turn, the model on older
    /// versions, and the prompt if LiteIsland was started after it.
    private func readTranscript(of session: ClaudeSession, after event: ClaudeEvent) {
        transcriptReads.removeValue(forKey: session.id)?.cancel()
        guard event.subagentID == nil, let path = session.transcriptPath,
              event.reply == nil || event.model == nil || session.card.exchange.prompt == nil
        else { return }
        let hasReply = event.reply != nil
        transcriptReads[session.id] = Task { [weak self, id = session.id, promptID = session.promptID] in
            var excerpt = await ClaudeTranscript.read(path: path, promptID: promptID)
            // The transcript may lag behind the hook.
            if hasReply { excerpt.reply = nil }
            await self?.enrich(id, with: excerpt)
        }
    }

    private func enrich(_ id: String, with excerpt: ClaudeTranscript.Excerpt) {
        // A later event knows better.
        guard !Task.isCancelled else { return }
        sessions[id]?.enrich(with: excerpt)
        publish()
    }
}
